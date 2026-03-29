import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    let preferences: AppPreferences
    let historyStore: CaptureHistoryStore
    let captureCoordinator: CaptureCoordinator

    private var menuBarController: MenuBarController?
    private var historyWindowController: NSWindowController?
    private var settingsWindowController: NSWindowController?
    private var onboardingWindowController: NSWindowController?
    private var hotKeyManager: GlobalHotKeyManager?
    private let permissionService = ScreenRecordingPermissionService()

    init(
        preferences: AppPreferences,
        historyStore: CaptureHistoryStore,
        captureCoordinator: CaptureCoordinator
    ) {
        self.preferences = preferences
        self.historyStore = historyStore
        self.captureCoordinator = captureCoordinator
    }

    func configure() {
        preferences.launchAtLoginEnabled = isLaunchAtLoginEnabled
        menuBarController = MenuBarController(appState: self)
        if isReadyForNormalUsage {
            registerHotKeyIfNeeded()
        }
    }

    var isReadyForNormalUsage: Bool {
        permissionService.currentStatus() == .granted
    }

    func updateKeyboardShortcut() {
        if isReadyForNormalUsage {
            registerHotKeyIfNeeded()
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
            registerHotKeyIfNeeded()
            showSettingsWindow()
        } else {
            preferences.completedOnboarding = false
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

    func showOnboardingWindow() {
        let controller: NSWindowController
        let viewModel = OnboardingViewModel(permissionService: permissionService) { [weak self] in
            guard let self else { return }
            self.preferences.completedOnboarding = true
            self.registerHotKeyIfNeeded()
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
            let window = makeWindow(title: "Pictora Settings", width: 560, height: 500)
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

    private func registerHotKeyIfNeeded() {
        if hotKeyManager == nil {
            hotKeyManager = GlobalHotKeyManager { [weak self] in
                guard let self else { return }
                Task { await self.captureCoordinator.capture() }
            }
        }
        hotKeyManager?.updateShortcut(preferences.keyboardShortcut)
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
