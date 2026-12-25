import AppKit
import AVFoundation
import Combine
import ServiceManagement
import SwiftUI

@MainActor
final class ShortcutRegistrationState: ObservableObject {
    @Published fileprivate(set) var error: String?
}

enum ShortcutAction: UInt32, CaseIterable {
    case captureRegion = 1
    case captureFullScreen = 2
    case toggleClipboardMode = 3
    case toggleAutoType = 5

    var minimumModifierCount: Int {
        self == .toggleAutoType ? 1 : 2
    }
}

@MainActor
final class AppState: ObservableObject {
    let preferences: AppPreferences
    let historyStore: CaptureHistoryStore
    let captureCoordinator: CaptureCoordinator
    let annotationCoordinator: AnnotationCoordinator
    let autoTypeController: AutoTypeController
    private let launchedAtLogin: Bool
    private let permissionService: ScreenRecordingPermissionProviding
    private let cameraPresenter: CameraCapturePresenting

    private var menuBarController: MenuBarController?
    private var historyWindowController: NSWindowController?
    private var settingsWindowController: NSWindowController?
    private var onboardingWindowController: NSWindowController?
    private var annotationEditorWindowController: NSWindowController?
    private var hotKeyManager: GlobalHotKeyManager?
    private var cancellables: Set<AnyCancellable> = []
    let shortcutRegistrationState = ShortcutRegistrationState()

    init(
        preferences: AppPreferences,
        historyStore: CaptureHistoryStore,
        captureCoordinator: CaptureCoordinator,
        annotationCoordinator: AnnotationCoordinator,
        autoTypeController: AutoTypeController,
        launchedAtLogin: Bool,
        permissionService: ScreenRecordingPermissionProviding? = nil,
        cameraPresenter: CameraCapturePresenting
    ) {
        self.preferences = preferences
        self.historyStore = historyStore
        self.captureCoordinator = captureCoordinator
        self.annotationCoordinator = annotationCoordinator
        self.autoTypeController = autoTypeController
        self.launchedAtLogin = launchedAtLogin
        self.permissionService = permissionService ?? ScreenRecordingPermissionService()
        self.cameraPresenter = cameraPresenter
    }

    func configure() {
        preferences.launchAtLoginEnabled = isLaunchAtLoginEnabled
        menuBarController = MenuBarController(appState: self)
        observeAutoType()
        registerHotKeysIfNeeded()
    }

    var isReadyForNormalUsage: Bool {
        permissionService.currentStatus() == .granted
    }

    func updateKeyboardShortcut(_ action: ShortcutAction, to shortcut: KeyboardShortcut) -> Bool {
        ensureHotKeyManager()
        var shortcuts = configuredShortcuts()
        shortcuts[action.rawValue] = shortcut

        do {
            try hotKeyManager?.updateShortcuts(shortcuts)
            setKeyboardShortcut(shortcut, for: action)
            shortcutRegistrationState.error = nil
            return true
        } catch {
            shortcutRegistrationState.error = error.localizedDescription
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Shortcut was not changed"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return false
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

    func presentConfigLoadIssueIfNeeded() {
        guard let issue = preferences.configLoadIssue else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        switch issue {
        case .partial(let backupURL):
            alert.messageText = "Some Pictora settings could not be read"
            alert.informativeText = "Valid settings were kept and invalid ones were reset. The original config file was saved as a backup at:\n\(backupURL.path)"
        case .malformed(let backupURL):
            alert.messageText = "Pictora settings could not be read"
            alert.informativeText = "The settings file was malformed, so defaults were restored. The original config file was saved as a backup at:\n\(backupURL.path)"
        case .unreadable(let configURL):
            alert.messageText = "Pictora settings could not be read"
            alert.informativeText = "The settings file at \(configURL.path) could not be read. It was left untouched and changes will not be saved this session."
        case .backupFailed(let configURL):
            alert.messageText = "Pictora settings could not be backed up"
            alert.informativeText = "The original settings file at \(configURL.path) was left untouched and changes will not be saved this session."
        }
        alert.addButton(withTitle: "OK")
        alert.runModal()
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

    func toggleAutoType() {
        autoTypeController.toggleTyping(
            cpm: preferences.autoTypeCPM,
            delay: preferences.autoTypeDelay
        )
    }

    func stopAutoType() {
        autoTypeController.stopTyping()
    }

    func shutdownCameraCapture() {
        cameraPresenter.shutdown()
    }

    func captureRegion() {
        if preferences.clipboardMode == .camera {
            cameraPresenter.present()
        } else {
            Task { await captureCoordinator.capture(kind: .regionInteractive) }
        }
    }

    func captureFullScreen() {
        if preferences.clipboardMode == .camera {
            cameraPresenter.present()
        } else {
            Task { await captureCoordinator.capture(kind: .fullScreen) }
        }
    }

    func performMenuCapture(kind: CaptureKind) {
        if preferences.clipboardMode == .camera {
            cameraPresenter.present()
        } else if isReadyForNormalUsage {
            switch kind {
            case .regionInteractive:
                captureRegion()
            case .fullScreen:
                captureFullScreen()
            }
        } else {
            showOnboardingWindow()
        }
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

    func showSettingsWindow(selectedTab: SettingsTab = .general) {
        let controller: NSWindowController
        let rootView = makeSettingsView(selectedTab: selectedTab)

        if let existing = settingsWindowController {
            existing.window?.contentView = NSHostingView(rootView: rootView)
            controller = existing
        } else {
            let window = makeWindow(title: "Pictora Settings", width: 640, height: 560)
            window.contentView = NSHostingView(rootView: rootView)
            let created = NSWindowController(window: window)
            settingsWindowController = created
            controller = created
        }

        present(windowController: controller)
    }

    private func makeSettingsView(selectedTab: SettingsTab) -> SettingsView {
        SettingsView(
            preferences: preferences,
            autoTypeController: autoTypeController,
            historyStore: historyStore,
            annotationCoordinator: annotationCoordinator,
            selectedTab: selectedTab,
            shortcutRegistrationState: shortcutRegistrationState,
            onShortcutChange: { [weak self] action, shortcut in
                self?.updateKeyboardShortcut(action, to: shortcut) ?? false
            },
            onLaunchAtLoginChange: { [weak self] in self?.updateLaunchAtLogin($0) },
            onOpenAnnotation: { [weak self] in
                self?.showAnnotationEditor()
            }
        )
    }

    @discardableResult
    private func registerHotKeysIfNeeded() -> Bool {
        ensureHotKeyManager()

        do {
            try hotKeyManager?.updateShortcuts(configuredShortcuts())
            shortcutRegistrationState.error = nil
            return true
        } catch {
            shortcutRegistrationState.error = error.localizedDescription
            return false
        }
    }

    private func ensureHotKeyManager() {
        guard hotKeyManager == nil else { return }

        hotKeyManager = GlobalHotKeyManager { [weak self] id in
            guard let self, let action = ShortcutAction(rawValue: id) else { return }
            switch action {
            case .captureRegion:
                self.captureRegion()
            case .captureFullScreen:
                self.captureFullScreen()
            case .toggleClipboardMode:
                self.toggleClipboardMode()
            case .toggleAutoType:
                self.toggleAutoType()
            }
        }
    }

    private func configuredShortcuts() -> [UInt32: KeyboardShortcut] {
        var shortcuts = [
            ShortcutAction.toggleAutoType.rawValue: preferences.autoTypeShortcut
        ]
        if isReadyForNormalUsage {
            shortcuts[ShortcutAction.captureRegion.rawValue] = preferences.regionCaptureShortcut
            shortcuts[ShortcutAction.captureFullScreen.rawValue] = preferences.fullScreenCaptureShortcut
            shortcuts[ShortcutAction.toggleClipboardMode.rawValue] = preferences.toggleClipboardModeShortcut
        }
        return shortcuts
    }

    private func setKeyboardShortcut(_ shortcut: KeyboardShortcut, for action: ShortcutAction) {
        switch action {
        case .captureRegion:
            preferences.regionCaptureShortcut = shortcut
        case .captureFullScreen:
            preferences.fullScreenCaptureShortcut = shortcut
        case .toggleClipboardMode:
            preferences.toggleClipboardModeShortcut = shortcut
        case .toggleAutoType:
            preferences.autoTypeShortcut = shortcut
        }
    }

    private func observeAutoType() {
        autoTypeController.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                self?.menuBarController?.refreshModeIndicator()
            }
            .store(in: &cancellables)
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
