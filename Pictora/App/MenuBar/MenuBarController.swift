import AppKit
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let appState: AppState
    private let launchAtLoginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private let startInMinimalItem = NSMenuItem(title: "Start in Minimal", action: #selector(toggleStartInMinimalMode), keyEquivalent: "")
    private let clipboardModeItem = NSMenuItem(title: "Clipboard Mode", action: #selector(toggleClipboardMode), keyEquivalent: "")

    init(appState: AppState) {
        self.appState = appState
        super.init()
        configureMenu()
    }

    private func configureMenu() {
        updateStatusItemAppearance()

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(NSMenuItem(title: "Capture Region", action: #selector(captureRegion), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Capture Full Screen", action: #selector(captureFullScreen), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(launchAtLoginItem)
        menu.addItem(startInMinimalItem)
        menu.addItem(clipboardModeItem)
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

    func refreshModeIndicator() {
        updateToggleStates()
    }

    private func updateStatusItemAppearance() {
        guard let button = statusItem.button else { return }
        let baseImage = NSImage(named: "MenuBarIcon") ?? NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Pictora")
        button.image = baseImage
        button.title = appState.preferences.clipboardMode == .ocrText ? " T" : " I"
        button.imagePosition = .imageLeft
        button.toolTip = appState.preferences.clipboardMode == .ocrText
            ? "Pictora mode: OCR Text"
            : "Pictora mode: Image"
    }

    private func updateToggleStates() {
        launchAtLoginItem.state = appState.isLaunchAtLoginEnabled ? .on : .off
        startInMinimalItem.state = appState.preferences.startInMinimalModeWhenLaunchingAtLogin ? .on : .off
        startInMinimalItem.isEnabled = appState.isLaunchAtLoginEnabled
        clipboardModeItem.title = appState.preferences.clipboardMode == .ocrText
            ? "Clipboard Mode: OCR Text"
            : "Clipboard Mode: Image"
        updateStatusItemAppearance()
    }

    @objc private func captureRegion() {
        if appState.isReadyForNormalUsage {
            appState.captureRegion()
        } else {
            appState.showOnboardingWindow()
        }
    }

    @objc private func captureFullScreen() {
        if appState.isReadyForNormalUsage {
            appState.captureFullScreen()
        } else {
            appState.showOnboardingWindow()
        }
    }

    @objc private func toggleLaunchAtLogin() {
        appState.updateLaunchAtLogin(!appState.isLaunchAtLoginEnabled)
        updateToggleStates()
    }

    @objc private func toggleStartInMinimalMode() {
        appState.preferences.startInMinimalModeWhenLaunchingAtLogin.toggle()
        updateToggleStates()
    }

    @objc private func toggleClipboardMode() {
        appState.toggleClipboardMode()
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
