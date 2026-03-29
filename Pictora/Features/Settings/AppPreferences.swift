import Foundation
import Combine

final class AppPreferences: ObservableObject {
    @Published var extractModeEnabled: Bool { didSet { persist() } }
    @Published var launchAtLoginEnabled: Bool { didSet { persist() } }
    @Published var localSaveDirectory: String { didSet { persist() } }
    @Published var rcloneExecutablePath: String { didSet { persist() } }
    @Published var rcloneConfigPath: String { didSet { persist() } }
    @Published var rcloneRemotePath: String { didSet { persist() } }
    @Published var shouldUploadToCloud: Bool { didSet { persist() } }
    @Published var storeExtractedTextInHistory: Bool { didSet { persist() } }
    @Published var keyboardShortcut: KeyboardShortcut { didSet { persist() } }
    @Published var completedOnboarding: Bool { didSet { persist() } }

    private let configStore: AppConfigStore

    init(configStore: AppConfigStore = AppConfigStore()) {
        self.configStore = configStore
        let config = configStore.load()
        self.extractModeEnabled = config.extractModeEnabled
        self.launchAtLoginEnabled = config.launchAtLoginEnabled
        self.localSaveDirectory = config.localSaveDirectory
        self.rcloneExecutablePath = config.rcloneExecutablePath
        self.rcloneConfigPath = config.rcloneConfigPath
        self.rcloneRemotePath = config.rcloneRemotePath
        self.shouldUploadToCloud = config.shouldUploadToCloud
        self.storeExtractedTextInHistory = config.storeExtractedTextInHistory
        self.keyboardShortcut = config.keyboardShortcut
        self.completedOnboarding = config.completedOnboarding
    }

    private func persist() {
        configStore.save(
            AppConfig(
                extractModeEnabled: extractModeEnabled,
                launchAtLoginEnabled: launchAtLoginEnabled,
                localSaveDirectory: localSaveDirectory,
                rcloneExecutablePath: rcloneExecutablePath,
                rcloneConfigPath: rcloneConfigPath,
                rcloneRemotePath: rcloneRemotePath,
                shouldUploadToCloud: shouldUploadToCloud,
                storeExtractedTextInHistory: storeExtractedTextInHistory,
                keyboardShortcut: keyboardShortcut,
                completedOnboarding: completedOnboarding
            )
        )
    }
}
