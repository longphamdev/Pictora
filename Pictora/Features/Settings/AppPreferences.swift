import Foundation
import Combine

final class AppPreferences: ObservableObject {
    @Published var clipboardMode: CaptureClipboardMode { didSet { persist() } }
    @Published var lastUsedCameraID: String? { didSet { persist() } }
    @Published var launchAtLoginEnabled: Bool { didSet { persist() } }
    @Published var startInMinimalModeWhenLaunchingAtLogin: Bool { didSet { persist() } }
    @Published var localSaveDirectory: String { didSet { persist() } }
    @Published var rcloneExecutablePath: String { didSet { persist() } }
    @Published var rcloneConfigPath: String { didSet { persist() } }
    @Published var rcloneRemotePath: String { didSet { persist() } }
    @Published var shouldUploadToCloud: Bool { didSet { persist() } }
    @Published var notificationsEnabled: Bool { didSet { persist() } }
    @Published var storeExtractedTextInHistory: Bool { didSet { persist() } }
    @Published var regionCaptureShortcut: KeyboardShortcut { didSet { persist() } }
    @Published var fullScreenCaptureShortcut: KeyboardShortcut { didSet { persist() } }
    @Published var toggleClipboardModeShortcut: KeyboardShortcut { didSet { persist() } }
    @Published var autoTypeCPM: Int { didSet { persist() } }
    @Published var autoTypeDelay: TimeInterval { didSet { persist() } }
    @Published var autoTypeShortcut: KeyboardShortcut { didSet { persist() } }
    @Published var completedOnboarding: Bool { didSet { persist() } }

    private let configStore: AppConfigStore

    var configLoadIssue: AppConfigLoadIssue? {
        configStore.loadIssue
    }

    init(configStore: AppConfigStore = AppConfigStore()) {
        self.configStore = configStore
        let config = configStore.load()
        self.clipboardMode = config.clipboardMode
        self.lastUsedCameraID = config.lastUsedCameraID
        self.launchAtLoginEnabled = config.launchAtLoginEnabled
        self.startInMinimalModeWhenLaunchingAtLogin = config.startInMinimalModeWhenLaunchingAtLogin
        self.localSaveDirectory = config.localSaveDirectory
        self.rcloneExecutablePath = config.rcloneExecutablePath
        self.rcloneConfigPath = config.rcloneConfigPath
        self.rcloneRemotePath = config.rcloneRemotePath
        self.shouldUploadToCloud = config.shouldUploadToCloud
        self.notificationsEnabled = config.notificationsEnabled
        self.storeExtractedTextInHistory = config.storeExtractedTextInHistory
        self.regionCaptureShortcut = config.regionCaptureShortcut
        self.fullScreenCaptureShortcut = config.fullScreenCaptureShortcut
        self.toggleClipboardModeShortcut = config.toggleClipboardModeShortcut
        self.autoTypeCPM = config.autoTypeCPM
        self.autoTypeDelay = config.autoTypeDelay
        self.autoTypeShortcut = config.autoTypeShortcut
        self.completedOnboarding = config.completedOnboarding
    }

    var extractModeEnabled: Bool {
        clipboardMode == .ocrText
    }

    func toggleClipboardMode() {
        clipboardMode.cycle()
    }

    private func persist() {
        configStore.save(
            AppConfig(
                clipboardMode: clipboardMode,
                lastUsedCameraID: lastUsedCameraID,
                launchAtLoginEnabled: launchAtLoginEnabled,
                startInMinimalModeWhenLaunchingAtLogin: startInMinimalModeWhenLaunchingAtLogin,
                localSaveDirectory: localSaveDirectory,
                rcloneExecutablePath: rcloneExecutablePath,
                rcloneConfigPath: rcloneConfigPath,
                rcloneRemotePath: rcloneRemotePath,
                shouldUploadToCloud: shouldUploadToCloud,
                notificationsEnabled: notificationsEnabled,
                storeExtractedTextInHistory: storeExtractedTextInHistory,
                regionCaptureShortcut: regionCaptureShortcut,
                fullScreenCaptureShortcut: fullScreenCaptureShortcut,
                toggleClipboardModeShortcut: toggleClipboardModeShortcut,
                autoTypeCPM: autoTypeCPM,
                autoTypeDelay: autoTypeDelay,
                autoTypeShortcut: autoTypeShortcut,
                completedOnboarding: completedOnboarding
            )
        )
    }
}
