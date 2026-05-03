import AppKit
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let appState: AppState
    private let launchAtLoginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private let startInMinimalItem = NSMenuItem(title: "Start in Minimal", action: #selector(toggleStartInMinimalMode), keyEquivalent: "")
    private let clipboardModeItem = NSMenuItem(title: "Clipboard Mode", action: #selector(toggleClipboardMode), keyEquivalent: "")
    private let aiAnswerModeItem = NSMenuItem(title: "AI Answer Mode", action: #selector(toggleAIAnswerMode), keyEquivalent: "")

    init(appState: AppState) {
        self.appState = appState
        super.init()
        configureMenu()
    }

    private func configureMenu() {
        updateStatusItemAppearance()

        let menu = NSMenu()
        menu.delegate = self

        let regionItem = NSMenuItem(title: "Capture Region", action: #selector(captureRegion), keyEquivalent: "")
        regionItem.keyEquivalentModifierMask = appState.preferences.regionCaptureShortcut.modifiers
        menu.addItem(regionItem)

        let fullScreenItem = NSMenuItem(title: "Capture Full Screen", action: #selector(captureFullScreen), keyEquivalent: "")
        fullScreenItem.keyEquivalentModifierMask = appState.preferences.fullScreenCaptureShortcut.modifiers
        menu.addItem(fullScreenItem)

        menu.addItem(.separator())
        menu.addItem(launchAtLoginItem)
        menu.addItem(startInMinimalItem)
        menu.addItem(clipboardModeItem)
        menu.addItem(aiAnswerModeItem)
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
        let clipboardIndicator = appState.preferences.clipboardMode == .ocrText ? "T" : "I"
        let aiIndicator = appState.preferences.aiAnswerModeEnabled ? " AI" : ""
        button.title = " \(clipboardIndicator)\(aiIndicator)"
        button.imagePosition = .imageLeading

        var tooltip = "Pictora"
        if appState.preferences.aiAnswerModeEnabled {
            tooltip += " — AI Answer Mode"
        } else if appState.preferences.clipboardMode == .ocrText {
            tooltip += " — OCR Text"
        } else {
            tooltip += " — Image"
        }
        button.toolTip = tooltip
    }

    private func updateToggleStates() {
        launchAtLoginItem.state = appState.isLaunchAtLoginEnabled ? .on : .off
        startInMinimalItem.state = appState.preferences.startInMinimalModeWhenLaunchingAtLogin ? .on : .off
        startInMinimalItem.isEnabled = appState.isLaunchAtLoginEnabled
        clipboardModeItem.title = appState.preferences.clipboardMode == .ocrText
            ? "Clipboard Mode: OCR Text"
            : "Clipboard Mode: Image"
        aiAnswerModeItem.title = appState.preferences.aiAnswerModeEnabled
            ? "AI Answer Mode: On"
            : "AI Answer Mode: Off"
        aiAnswerModeItem.state = appState.preferences.aiAnswerModeEnabled ? .on : .off
        aiAnswerModeItem.isEnabled = appState.preferences.isAIAnswerModeAvailable || appState.preferences.aiAnswerModeEnabled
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

    @objc private func toggleAIAnswerMode() {
        appState.toggleAIAnswerMode()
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
