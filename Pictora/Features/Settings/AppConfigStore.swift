import Foundation

final class AppConfigStore {
    private let fileManager: FileManager
    private let defaults: UserDefaults

    init(fileManager: FileManager = .default, defaults: UserDefaults = .standard) {
        self.fileManager = fileManager
        self.defaults = defaults
    }

    func load() -> AppConfig {
        let url = configURL()
        if let data = try? Data(contentsOf: url),
           let config = try? JSONDecoder().decode(AppConfig.self, from: data) {
            return config
        }

        let migrated = migrateFromUserDefaults()
        save(migrated)
        return migrated
    }

    func save(_ config: AppConfig) {
        let url = configURL()
        let directory = url.deletingLastPathComponent()
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: url, options: .atomic)
        }
    }

    func configURL() -> URL {
        fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("pictora", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    private func migrateFromUserDefaults() -> AppConfig {
        var config = AppConfig()
        let extractModeEnabled = defaults.object(forKey: "extractModeEnabled") as? Bool
        config.clipboardMode = (extractModeEnabled ?? true) ? .ocrText : .image
        config.launchAtLoginEnabled = defaults.object(forKey: "launchAtLoginEnabled") as? Bool ?? config.launchAtLoginEnabled
        config.startInMinimalModeWhenLaunchingAtLogin = defaults.object(forKey: "startInMinimalModeWhenLaunchingAtLogin") as? Bool ?? config.startInMinimalModeWhenLaunchingAtLogin
        config.rcloneExecutablePath = defaults.string(forKey: "rcloneExecutablePath") ?? config.rcloneExecutablePath
        config.rcloneConfigPath = defaults.string(forKey: "rcloneConfigPath") ?? config.rcloneConfigPath
        config.rcloneRemotePath = defaults.string(forKey: "rcloneRemotePath") ?? config.rcloneRemotePath
        config.shouldUploadToCloud = defaults.bool(forKey: "shouldUploadToCloud")
        config.notificationsEnabled = defaults.object(forKey: "notificationsEnabled") as? Bool ?? config.notificationsEnabled
        config.storeExtractedTextInHistory = defaults.object(forKey: "storeExtractedTextInHistory") as? Bool ?? config.storeExtractedTextInHistory
        if let data = defaults.data(forKey: "keyboardShortcut"),
           let shortcut = try? JSONDecoder().decode(KeyboardShortcut.self, from: data) {
            config.regionCaptureShortcut = shortcut
        }
        config.completedOnboarding = defaults.object(forKey: "completedOnboarding") as? Bool ?? config.completedOnboarding
        return config
    }
}
