import AppKit
import AVFoundation
import ServiceManagement
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    let preferences: AppPreferences
    let historyStore: CaptureHistoryStore
    let captureCoordinator: CaptureCoordinator
    private let launchedAtLogin: Bool

    private var menuBarController: MenuBarController?
    private var historyWindowController: NSWindowController?
    private var settingsWindowController: NSWindowController?
    private var onboardingWindowController: NSWindowController?
    private var hotKeyManager: GlobalHotKeyManager?
    private let permissionService = ScreenRecordingPermissionService()

    private enum HotKeyAction: UInt32 {
        case captureRegion = 1
        case captureFullScreen = 2
        case toggleClipboardMode = 3
    }

    init(
        preferences: AppPreferences,
        historyStore: CaptureHistoryStore,
        captureCoordinator: CaptureCoordinator,
        launchedAtLogin: Bool
    ) {
        self.preferences = preferences
        self.historyStore = historyStore
        self.captureCoordinator = captureCoordinator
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
                    onShortcutChange: { [weak self] in self?.updateKeyboardShortcut() },
                    onLaunchAtLoginChange: { [weak self] in self?.updateLaunchAtLogin($0) }
                )
            )
            controller = existing
        } else {
            let window = makeWindow(title: "Pictora Settings", width: 560, height: 560)
            window.contentView = NSHostingView(
                rootView: SettingsView(
                    preferences: preferences,
                    onShortcutChange: { [weak self] in self?.updateKeyboardShortcut() },
                    onLaunchAtLoginChange: { [weak self] in self?.updateLaunchAtLogin($0) }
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
                }
            }
        }

        hotKeyManager?.updateShortcuts([
            HotKeyAction.captureRegion.rawValue: preferences.regionCaptureShortcut,
            HotKeyAction.captureFullScreen.rawValue: preferences.fullScreenCaptureShortcut,
            HotKeyAction.toggleClipboardMode.rawValue: preferences.toggleClipboardModeShortcut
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
