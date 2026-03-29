import Foundation

struct AppConfig: Codable {
    static let defaultRcloneConfigPath = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config", isDirectory: true)
        .appendingPathComponent("rclone", isDirectory: true)
        .appendingPathComponent("rclone.conf")
        .path

    var version: Int = 1
    var extractModeEnabled: Bool = true
    var launchAtLoginEnabled: Bool = false
    var localSaveDirectory: String = ""
    var rcloneExecutablePath: String = "/usr/local/bin/rclone"
    var rcloneConfigPath: String = AppConfig.defaultRcloneConfigPath
    var rcloneRemotePath: String = ""
    var shouldUploadToCloud: Bool = false
    var storeExtractedTextInHistory: Bool = false
    var keyboardShortcut: KeyboardShortcut = .default
    var completedOnboarding: Bool = false
}
