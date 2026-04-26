import Foundation

enum CaptureClipboardMode: String, Codable {
    case ocrText
    case image

    mutating func toggle() {
        self = self == .ocrText ? .image : .ocrText
    }
}

struct AppConfig: Codable {
    static let defaultRcloneConfigPath = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config", isDirectory: true)
        .appendingPathComponent("rclone", isDirectory: true)
        .appendingPathComponent("rclone.conf")
        .path

    var version: Int = 2
    var clipboardMode: CaptureClipboardMode = .ocrText
    var launchAtLoginEnabled: Bool = false
    var startInMinimalModeWhenLaunchingAtLogin: Bool = false
    var localSaveDirectory: String = ""
    var rcloneExecutablePath: String = "/usr/local/bin/rclone"
    var rcloneConfigPath: String = AppConfig.defaultRcloneConfigPath
    var rcloneRemotePath: String = ""
    var shouldUploadToCloud: Bool = false
    var notificationsEnabled: Bool = true
    var storeExtractedTextInHistory: Bool = false
    var regionCaptureShortcut: KeyboardShortcut = .captureRegion
    var fullScreenCaptureShortcut: KeyboardShortcut = .captureFullScreen
    var toggleClipboardModeShortcut: KeyboardShortcut = .toggleClipboardMode
    var completedOnboarding: Bool = false

    enum CodingKeys: String, CodingKey {
        case version
        case clipboardMode
        case launchAtLoginEnabled
        case startInMinimalModeWhenLaunchingAtLogin
        case localSaveDirectory
        case rcloneExecutablePath
        case rcloneConfigPath
        case rcloneRemotePath
        case shouldUploadToCloud
        case notificationsEnabled
        case storeExtractedTextInHistory
        case regionCaptureShortcut
        case fullScreenCaptureShortcut
        case toggleClipboardModeShortcut
        case completedOnboarding

        case extractModeEnabled
        case keyboardShortcut
    }

    init() {}

    init(
        version: Int = 2,
        clipboardMode: CaptureClipboardMode = .ocrText,
        launchAtLoginEnabled: Bool = false,
        startInMinimalModeWhenLaunchingAtLogin: Bool = false,
        localSaveDirectory: String = "",
        rcloneExecutablePath: String = "/usr/local/bin/rclone",
        rcloneConfigPath: String = AppConfig.defaultRcloneConfigPath,
        rcloneRemotePath: String = "",
        shouldUploadToCloud: Bool = false,
        notificationsEnabled: Bool = true,
        storeExtractedTextInHistory: Bool = false,
        regionCaptureShortcut: KeyboardShortcut = .captureRegion,
        fullScreenCaptureShortcut: KeyboardShortcut = .captureFullScreen,
        toggleClipboardModeShortcut: KeyboardShortcut = .toggleClipboardMode,
        completedOnboarding: Bool = false
    ) {
        self.version = version
        self.clipboardMode = clipboardMode
        self.launchAtLoginEnabled = launchAtLoginEnabled
        self.startInMinimalModeWhenLaunchingAtLogin = startInMinimalModeWhenLaunchingAtLogin
        self.localSaveDirectory = localSaveDirectory
        self.rcloneExecutablePath = rcloneExecutablePath
        self.rcloneConfigPath = rcloneConfigPath
        self.rcloneRemotePath = rcloneRemotePath
        self.shouldUploadToCloud = shouldUploadToCloud
        self.notificationsEnabled = notificationsEnabled
        self.storeExtractedTextInHistory = storeExtractedTextInHistory
        self.regionCaptureShortcut = regionCaptureShortcut
        self.fullScreenCaptureShortcut = fullScreenCaptureShortcut
        self.toggleClipboardModeShortcut = toggleClipboardModeShortcut
        self.completedOnboarding = completedOnboarding
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 2
        launchAtLoginEnabled = try container.decodeIfPresent(Bool.self, forKey: .launchAtLoginEnabled) ?? false
        startInMinimalModeWhenLaunchingAtLogin = try container.decodeIfPresent(Bool.self, forKey: .startInMinimalModeWhenLaunchingAtLogin) ?? false
        localSaveDirectory = try container.decodeIfPresent(String.self, forKey: .localSaveDirectory) ?? ""
        rcloneExecutablePath = try container.decodeIfPresent(String.self, forKey: .rcloneExecutablePath) ?? "/usr/local/bin/rclone"
        rcloneConfigPath = try container.decodeIfPresent(String.self, forKey: .rcloneConfigPath) ?? AppConfig.defaultRcloneConfigPath
        rcloneRemotePath = try container.decodeIfPresent(String.self, forKey: .rcloneRemotePath) ?? ""
        shouldUploadToCloud = try container.decodeIfPresent(Bool.self, forKey: .shouldUploadToCloud) ?? false
        notificationsEnabled = try container.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true
        storeExtractedTextInHistory = try container.decodeIfPresent(Bool.self, forKey: .storeExtractedTextInHistory) ?? false
        completedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .completedOnboarding) ?? false

        let oldShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .keyboardShortcut)
        regionCaptureShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .regionCaptureShortcut) ?? oldShortcut ?? .captureRegion
        fullScreenCaptureShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .fullScreenCaptureShortcut) ?? .captureFullScreen
        toggleClipboardModeShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .toggleClipboardModeShortcut) ?? .toggleClipboardMode

        if let mode = try container.decodeIfPresent(CaptureClipboardMode.self, forKey: .clipboardMode) {
            clipboardMode = mode
        } else {
            let extractModeEnabled = try container.decodeIfPresent(Bool.self, forKey: .extractModeEnabled) ?? true
            clipboardMode = extractModeEnabled ? .ocrText : .image
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(clipboardMode, forKey: .clipboardMode)
        try container.encode(launchAtLoginEnabled, forKey: .launchAtLoginEnabled)
        try container.encode(startInMinimalModeWhenLaunchingAtLogin, forKey: .startInMinimalModeWhenLaunchingAtLogin)
        try container.encode(localSaveDirectory, forKey: .localSaveDirectory)
        try container.encode(rcloneExecutablePath, forKey: .rcloneExecutablePath)
        try container.encode(rcloneConfigPath, forKey: .rcloneConfigPath)
        try container.encode(rcloneRemotePath, forKey: .rcloneRemotePath)
        try container.encode(shouldUploadToCloud, forKey: .shouldUploadToCloud)
        try container.encode(notificationsEnabled, forKey: .notificationsEnabled)
        try container.encode(storeExtractedTextInHistory, forKey: .storeExtractedTextInHistory)
        try container.encode(regionCaptureShortcut, forKey: .regionCaptureShortcut)
        try container.encode(fullScreenCaptureShortcut, forKey: .fullScreenCaptureShortcut)
        try container.encode(toggleClipboardModeShortcut, forKey: .toggleClipboardModeShortcut)
        try container.encode(completedOnboarding, forKey: .completedOnboarding)
    }
}
