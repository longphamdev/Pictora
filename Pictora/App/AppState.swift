import AppKit
import AVFoundation
import ServiceManagement
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    let preferences: AppPreferences
    let historyStore: CaptureHistoryStore
    let captureCoordinator: CaptureCoordinator
    let annotationCoordinator: AnnotationCoordinator
    private let aiAnswerService: AIAnswerService
    private let aiAnswerOverlayController: AIAnswerOverlayController

    var aiAnswerOverlay: AIAnswerOverlayController { aiAnswerOverlayController }
    private let launchedAtLogin: Bool

    private var menuBarController: MenuBarController?
    private var historyWindowController: NSWindowController?
    private var settingsWindowController: NSWindowController?
    private var onboardingWindowController: NSWindowController?
    private var annotationEditorWindowController: NSWindowController?
    private var hotKeyManager: GlobalHotKeyManager?
    private let permissionService = ScreenRecordingPermissionService()

    private enum HotKeyAction: UInt32 {
        case captureRegion = 1
        case captureFullScreen = 2
        case toggleClipboardMode = 3
        case toggleAIAnswerMode = 4
    }

    init(
        preferences: AppPreferences,
        historyStore: CaptureHistoryStore,
        captureCoordinator: CaptureCoordinator,
        annotationCoordinator: AnnotationCoordinator,
        aiAnswerService: AIAnswerService,
        aiAnswerOverlayController: AIAnswerOverlayController,
        launchedAtLogin: Bool
    ) {
        self.preferences = preferences
        self.historyStore = historyStore
        self.captureCoordinator = captureCoordinator
        self.annotationCoordinator = annotationCoordinator
        self.aiAnswerService = aiAnswerService
        self.aiAnswerOverlayController = aiAnswerOverlayController
        self.launchedAtLogin = launchedAtLogin
    }

    func configure() {
        preferences.launchAtLoginEnabled = isLaunchAtLoginEnabled
        menuBarController = MenuBarController(appState: self)
        if isReadyForNormalUsage {
            registerHotKeysIfNeeded()
        }
    }

    var isReadyForNormalUsage: Bool {
        permissionService.currentStatus() == .granted
    }

    func updateKeyboardShortcut() {
        if isReadyForNormalUsage {
            registerHotKeysIfNeeded()
        }
    }

    func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            preferences.launchAtLoginEnabled = enabled
        } catch {
            preferences.launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
        }
    }

    var isLaunchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func handleLaunch() {
        if isReadyForNormalUsage {
            preferences.completedOnboarding = true
            registerHotKeysIfNeeded()
            if !(launchedAtLogin && preferences.startInMinimalModeWhenLaunchingAtLogin) {
                showSettingsWindow()
            }
        } else {
            preferences.completedOnboarding = false
            showOnboardingWindow()
        }
    }

    func toggleClipboardMode() {
        preferences.toggleClipboardMode()
        menuBarController?.refreshModeIndicator()
        NSSound.beep()
    }

    func toggleAIAnswerMode() {
        guard preferences.isAIAnswerModeAvailable else {
            NSSound.beep()
            showSettingsWindow()
            return
        }

        if preferences.aiAnswerModeEnabled {
            disableAIAnswerMode()
        } else {
            enableAIAnswerMode()
        }
        menuBarController?.refreshModeIndicator()
        NSSound.beep()
    }

    private func enableAIAnswerMode() {
        preferences.aiAnswerModeEnabled = true
        aiAnswerOverlayController.show()
        aiAnswerOverlayController.setState(.idle)
    }

    private func disableAIAnswerMode() {
        preferences.aiAnswerModeEnabled = false
        aiAnswerOverlayController.hide()
    }

    func testAIAnswerConnection() async -> String? {
        let configuration = AIAnswerConfiguration(
            baseURL: preferences.aiAnswerBaseURL,
            model: preferences.aiAnswerModel,
            systemPrompt: preferences.aiAnswerSystemPrompt,
            apiKey: preferences.aiAnswerAPIKey
        )

        do {
            try await aiAnswerService.testConnection(configuration: configuration)
            preferences.aiAnswerConnectionTestPassed = true
            return nil
        } catch {
            preferences.aiAnswerConnectionTestPassed = false
            preferences.aiAnswerModeEnabled = false
            return error.localizedDescription
        }
    }

    func fetchAvailableModels() async throws -> [String] {
        let configuration = AIAnswerConfiguration(
            baseURL: preferences.aiAnswerBaseURL,
            model: preferences.aiAnswerModel,
            systemPrompt: preferences.aiAnswerSystemPrompt,
            apiKey: preferences.aiAnswerAPIKey
        )
        return try await aiAnswerService.fetchAvailableModels(configuration: configuration)
    }

    func captureRegion() {
        Task { await captureCoordinator.capture(kind: .regionInteractive) }
    }

    func captureFullScreen() {
        Task { await captureCoordinator.capture(kind: .fullScreen) }
    }

    func showHistoryWindow() {
        let controller: NSWindowController

        if let existing = historyWindowController {
            existing.window?.contentView = NSHostingView(rootView: HistoryView(historyStore: historyStore))
            controller = existing
        } else {
            let window = makeWindow(title: "Pictora History", width: 560, height: 360)
            window.contentView = NSHostingView(rootView: HistoryView(historyStore: historyStore))
            let created = NSWindowController(window: window)
            historyWindowController = created
            controller = created
        }

        present(windowController: controller)
    }

    func showAnnotationEditor() {
        annotationCoordinator.refreshAvailability()
        guard let loaded = annotationCoordinator.loadImageForEditing() else {
            return
        }

        if let existing = annotationEditorWindowController {
            existing.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let renderer = AnnotationRenderer()
        let exportService = AnnotationExportService(
            clipboardService: captureCoordinator.clipboardService
        )
        let viewModel = AnnotationEditorViewModel(
            sourceImage: loaded.source,
            sourceURL: loaded.url,
            record: loaded.record,
            exportService: exportService,
            renderer: renderer
        )

        let controller = AnnotationEditorWindowController(viewModel: viewModel) { [weak self] exported, path in
            guard let self else { return }
            self.annotationEditorWindowController = nil
            if exported, let path = path {
                self.annotationCoordinator.didExport(path: path.path)
            }
        }

        annotationEditorWindowController = controller
        controller.bringForward()
    }

    func showOnboardingWindow() {
        let controller: NSWindowController
        let viewModel = OnboardingViewModel(permissionService: permissionService) { [weak self] in
            guard let self else { return }
            self.preferences.completedOnboarding = true
            self.registerHotKeysIfNeeded()
            self.onboardingWindowController?.close()
            self.showSettingsWindow()
        }

        if let existing = onboardingWindowController {
            existing.window?.contentView = NSHostingView(rootView: OnboardingView(viewModel: viewModel))
            controller = existing
        } else {
            let window = makeWindow(title: "Welcome to Pictora", width: 560, height: 340)
            window.contentView = NSHostingView(rootView: OnboardingView(viewModel: viewModel))
            let created = NSWindowController(window: window)
            onboardingWindowController = created
            controller = created
        }

        present(windowController: controller)
    }

    func showSettingsWindow() {
        let controller: NSWindowController

        if let existing = settingsWindowController {
            existing.window?.contentView = NSHostingView(
                rootView: SettingsView(
                    preferences: preferences,
                    historyStore: historyStore,
                    annotationCoordinator: annotationCoordinator,
                    onShortcutChange: { [weak self] in self?.updateKeyboardShortcut() },
                    onLaunchAtLoginChange: { [weak self] in self?.updateLaunchAtLogin($0) },
                    onAIConnectionTest: { [weak self] in
                        guard let self else { return "App state unavailable" }
                        return await self.testAIAnswerConnection()
                    },
                    onAIEnabledChange: { [weak self] enabled in
                        guard let self else { return }
                        if enabled {
                            self.aiAnswerOverlayController.show()
                            self.aiAnswerOverlayController.setState(.idle)
                        } else {
                            self.aiAnswerOverlayController.hide()
                        }
                    },
                    onFetchModels: { [weak self] in
                        guard let self else { return [] }
                        do {
                            return try await self.fetchAvailableModels()
                        } catch {
                            return []
                        }
                    },
                    onOpenAnnotation: { [weak self] in
                        self?.showAnnotationEditor()
                    }
                )
            )
            controller = existing
        } else {
            let window = makeWindow(title: "Pictora Settings", width: 560, height: 560)
            window.contentView = NSHostingView(
                rootView: SettingsView(
                    preferences: preferences,
                    historyStore: historyStore,
                    annotationCoordinator: annotationCoordinator,
                    onShortcutChange: { [weak self] in self?.updateKeyboardShortcut() },
                    onLaunchAtLoginChange: { [weak self] in self?.updateLaunchAtLogin($0) },
                    onAIConnectionTest: { [weak self] in
                        guard let self else { return "App state unavailable" }
                        return await self.testAIAnswerConnection()
                    },
                    onAIEnabledChange: { [weak self] enabled in
                        guard let self else { return }
                        if enabled {
                            self.aiAnswerOverlayController.show()
                            self.aiAnswerOverlayController.setState(.idle)
                        } else {
                            self.aiAnswerOverlayController.hide()
                        }
                    },
                    onFetchModels: { [weak self] in
                        guard let self else { return [] }
                        do {
                            return try await self.fetchAvailableModels()
                        } catch {
                            return []
                        }
                    },
                    onOpenAnnotation: { [weak self] in
                        self?.showAnnotationEditor()
                    }
                )
            )
            let created = NSWindowController(window: window)
            settingsWindowController = created
            controller = created
        }

        present(windowController: controller)
    }

    private func registerHotKeysIfNeeded() {
        if hotKeyManager == nil {
            hotKeyManager = GlobalHotKeyManager { [weak self] id in
                guard let self else { return }
                guard let action = HotKeyAction(rawValue: id) else { return }
                switch action {
                case .captureRegion:
                    self.captureRegion()
                case .captureFullScreen:
                    self.captureFullScreen()
                case .toggleClipboardMode:
                    self.toggleClipboardMode()
                case .toggleAIAnswerMode:
                    self.toggleAIAnswerMode()
                }
            }
        }

        hotKeyManager?.updateShortcuts([
            HotKeyAction.captureRegion.rawValue: preferences.regionCaptureShortcut,
            HotKeyAction.captureFullScreen.rawValue: preferences.fullScreenCaptureShortcut,
            HotKeyAction.toggleClipboardMode.rawValue: preferences.toggleClipboardModeShortcut,
            HotKeyAction.toggleAIAnswerMode.rawValue: preferences.aiAnswerShortcut
        ])
    }

    private func makeWindow(title: String, width: CGFloat, height: CGFloat) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        return window
    }

    private func present(windowController: NSWindowController) {
        windowController.showWindow(nil)
        windowController.window?.center()
        windowController.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
