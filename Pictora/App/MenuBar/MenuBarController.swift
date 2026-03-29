import AppKit
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let appState: AppState
    private let launchAtLoginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private let extractModeItem = NSMenuItem(title: "Enable Extraction", action: #selector(toggleExtractMode), keyEquivalent: "")

    init(appState: AppState) {
        self.appState = appState
        super.init()
        configureMenu()
    }

    private func configureMenu() {
        if let button = statusItem.button {
            let image = NSImage(named: "MenuBarIcon") ?? NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Pictora")
            button.image = image
        }

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(NSMenuItem(title: "Capture", action: #selector(capture), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(launchAtLoginItem)
        menu.addItem(extractModeItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "History", action: #selector(showHistory), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Settings", action: #selector(showSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Pictora", action: #selector(quit), keyEquivalent: "q"))
        menu.items.forEach { $0.target = self }
        updateToggleStates()
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        updateToggleStates()
    }

    private func updateToggleStates() {
        launchAtLoginItem.state = appState.isLaunchAtLoginEnabled ? .on : .off
        extractModeItem.state = appState.preferences.extractModeEnabled ? .on : .off
    }

    @objc private func capture() {
        if appState.isReadyForNormalUsage {
            Task { await appState.captureCoordinator.capture() }
        } else {
            appState.showOnboardingWindow()
        }
    }

    @objc private func toggleLaunchAtLogin() {
        appState.updateLaunchAtLogin(!appState.isLaunchAtLoginEnabled)
        updateToggleStates()
    }

    @objc private func toggleExtractMode() {
        appState.preferences.extractModeEnabled.toggle()
        updateToggleStates()
    }

    @objc private func showHistory() {
        DispatchQueue.main.async { [appState] in
            if appState.isReadyForNormalUsage {
                appState.showHistoryWindow()
            } else {
                appState.showOnboardingWindow()
            }
        }
    }

    @objc private func showSettings() {
        DispatchQueue.main.async { [appState] in
            appState.showSettingsWindow()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
