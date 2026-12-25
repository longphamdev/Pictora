import Darwin
import Foundation

enum AppConfigLoadIssue: Equatable {
    case partial(backupURL: URL)
    case malformed(backupURL: URL)
    case unreadable(configURL: URL)
    case backupFailed(configURL: URL)
}

final class AppConfigStore {
    private let fileManager: FileManager
    private let defaults: UserDefaults
    private var writesBlocked = false

    private(set) var loadIssue: AppConfigLoadIssue?

    init(fileManager: FileManager = .default, defaults: UserDefaults = .standard) {
        self.fileManager = fileManager
        self.defaults = defaults
    }

    func load() -> AppConfig {
        writesBlocked = false
        loadIssue = nil
        let url = configURL()

        guard fileManager.fileExists(atPath: url.path) else {
            let migrated = migrateFromUserDefaults()
            save(migrated)
            return migrated
        }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            writesBlocked = true
            loadIssue = .unreadable(configURL: url)
            return migrateFromUserDefaults()
        }

        if let config = try? JSONDecoder().decode(AppConfig.self, from: data) {
            return config
        }

        let recovered = try? JSONDecoder().decode(RecoveringAppConfig.self, from: data)
        let config = recovered?.config ?? migrateFromUserDefaults()
        guard let backupURL = backupOriginal(data, at: url) else {
            writesBlocked = true
            loadIssue = .backupFailed(configURL: url)
            return config
        }

        loadIssue = recovered != nil
            ? .partial(backupURL: backupURL)
            : .malformed(backupURL: backupURL)
        save(config)
        return config
    }

    func save(_ config: AppConfig) {
        guard !writesBlocked else { return }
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

    private func backupOriginal(_ data: Data, at url: URL) -> URL? {
        let directory = url.deletingLastPathComponent()
        let backupName = url.lastPathComponent + ".backup"
        var candidate = directory.appendingPathComponent(backupName)
        var suffix = 1

        while true {
            let fd = open(candidate.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            if fd >= 0 {
                _ = fchmod(fd, 0o600)
                let wrote = data.withUnsafeBytes { raw -> Bool in
                    guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return true }
                    var offset = 0
                    while offset < data.count {
                        let written = write(fd, base + offset, data.count - offset)
                        if written <= 0 { return false }
                        offset += written
                    }
                    return true
                }
                if wrote { _ = fsync(fd) }
                close(fd)
                if wrote { return candidate }
                unlink(candidate.path)
                return nil
            }
            if errno != EEXIST {
                return nil
            }
            candidate = directory.appendingPathComponent("\(backupName)-\(suffix)")
            suffix += 1
            if suffix > 10_000 {
                return nil
            }
        }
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
