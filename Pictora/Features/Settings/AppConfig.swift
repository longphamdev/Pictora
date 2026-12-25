import Foundation

enum CaptureClipboardMode: String, Codable {
    case ocrText
    case image
    case camera

    mutating func cycle() {
        switch self {
        case .ocrText:
            self = .image
        case .image:
            self = .camera
        case .camera:
            self = .ocrText
        }
    }

    mutating func toggle() {
        cycle()
    }
}

struct AppConfig: Codable {
    static let defaultRcloneConfigPath = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config", isDirectory: true)
        .appendingPathComponent("rclone", isDirectory: true)
        .appendingPathComponent("rclone.conf")
        .path

    var version: Int = 3
    var clipboardMode: CaptureClipboardMode = .ocrText
    var cameraModeEnabled: Bool = false
    var lastUsedCameraID: String? = nil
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
    var autoTypeCPM: Int = AutoTypeConfiguration.defaultCPM
    var autoTypeDelay: TimeInterval = AutoTypeConfiguration.defaultDelay
    var autoTypeShortcut: KeyboardShortcut = .toggleAutoType
    var completedOnboarding: Bool = false

    enum CodingKeys: String, CodingKey {
        case version
        case clipboardMode
        case cameraModeEnabled
        case lastUsedCameraID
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
        case autoTypeCPM
        case autoTypeDelay
        case autoTypeShortcut
        case completedOnboarding

        case extractModeEnabled
        case keyboardShortcut
    }

    init() {}

    init(
        version: Int = 3,
        clipboardMode: CaptureClipboardMode = .ocrText,
        lastUsedCameraID: String? = nil,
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
        autoTypeCPM: Int = AutoTypeConfiguration.defaultCPM,
        autoTypeDelay: TimeInterval = AutoTypeConfiguration.defaultDelay,
        autoTypeShortcut: KeyboardShortcut = .toggleAutoType,
        completedOnboarding: Bool = false
    ) {
        self.version = version
        self.clipboardMode = clipboardMode
        self.cameraModeEnabled = clipboardMode == .camera
        self.lastUsedCameraID = lastUsedCameraID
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
        self.autoTypeCPM = autoTypeCPM
        self.autoTypeDelay = autoTypeDelay
        self.autoTypeShortcut = autoTypeShortcut
        self.completedOnboarding = completedOnboarding
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = max(try container.decodeIfPresent(Int.self, forKey: .version) ?? 2, 3)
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
        let decodedCPM = try container.decodeIfPresent(Int.self, forKey: .autoTypeCPM) ?? AutoTypeConfiguration.defaultCPM
        autoTypeCPM = min(max(decodedCPM, AutoTypeConfiguration.cpmRange.lowerBound), AutoTypeConfiguration.cpmRange.upperBound)
        let decodedDelay = try container.decodeIfPresent(TimeInterval.self, forKey: .autoTypeDelay) ?? AutoTypeConfiguration.defaultDelay
        autoTypeDelay = min(max(decodedDelay, AutoTypeConfiguration.delayRange.lowerBound), AutoTypeConfiguration.delayRange.upperBound)
        autoTypeShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .autoTypeShortcut) ?? .toggleAutoType

        let cameraModeEnabled = try container.decodeIfPresent(Bool.self, forKey: .cameraModeEnabled) ?? false
        if let mode = try container.decodeIfPresent(CaptureClipboardMode.self, forKey: .clipboardMode) {
            clipboardMode = (cameraModeEnabled || mode == .camera) ? .camera : mode
        } else {
            let extractModeEnabled = try container.decodeIfPresent(Bool.self, forKey: .extractModeEnabled) ?? true
            clipboardMode = cameraModeEnabled ? .camera : (extractModeEnabled ? .ocrText : .image)
        }
        self.cameraModeEnabled = clipboardMode == .camera
        lastUsedCameraID = try container.decodeIfPresent(String.self, forKey: .lastUsedCameraID)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        if clipboardMode == .camera {
            // Keep the persisted clipboardMode valid for older Pictora builds, which fail to
            // decode an unknown enum value and reset the whole config file.
            try container.encode(CaptureClipboardMode.image, forKey: .clipboardMode)
            try container.encode(true, forKey: .cameraModeEnabled)
        } else {
            try container.encode(clipboardMode, forKey: .clipboardMode)
        }
        try container.encodeIfPresent(lastUsedCameraID, forKey: .lastUsedCameraID)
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
        try container.encode(autoTypeCPM, forKey: .autoTypeCPM)
        try container.encode(autoTypeDelay, forKey: .autoTypeDelay)
        try container.encode(autoTypeShortcut, forKey: .autoTypeShortcut)
        try container.encode(completedOnboarding, forKey: .completedOnboarding)
    }
}

struct RecoveringAppConfig: Decodable {
    let config: AppConfig
    let hasInvalidFields: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: AppConfig.CodingKeys.self)
        var invalid = false

        func decode<T: Decodable>(_ type: T.Type, _ key: AppConfig.CodingKeys) -> T? {
            do {
                return try container.decodeIfPresent(type, forKey: key)
            } catch {
                invalid = true
                return nil
            }
        }

        var config = AppConfig()
        config.version = max(decode(Int.self, .version) ?? 2, 3)
        config.launchAtLoginEnabled = decode(Bool.self, .launchAtLoginEnabled) ?? false
        config.startInMinimalModeWhenLaunchingAtLogin = decode(Bool.self, .startInMinimalModeWhenLaunchingAtLogin) ?? false
        config.localSaveDirectory = decode(String.self, .localSaveDirectory) ?? ""
        config.rcloneExecutablePath = decode(String.self, .rcloneExecutablePath) ?? "/usr/local/bin/rclone"
        config.rcloneConfigPath = decode(String.self, .rcloneConfigPath) ?? AppConfig.defaultRcloneConfigPath
        config.rcloneRemotePath = decode(String.self, .rcloneRemotePath) ?? ""
        config.shouldUploadToCloud = decode(Bool.self, .shouldUploadToCloud) ?? false
        config.notificationsEnabled = decode(Bool.self, .notificationsEnabled) ?? true
        config.storeExtractedTextInHistory = decode(Bool.self, .storeExtractedTextInHistory) ?? false
        config.completedOnboarding = decode(Bool.self, .completedOnboarding) ?? false

        let oldShortcut = decode(KeyboardShortcut.self, .keyboardShortcut)
        config.regionCaptureShortcut = decode(KeyboardShortcut.self, .regionCaptureShortcut) ?? oldShortcut ?? .captureRegion
        config.fullScreenCaptureShortcut = decode(KeyboardShortcut.self, .fullScreenCaptureShortcut) ?? .captureFullScreen
        config.toggleClipboardModeShortcut = decode(KeyboardShortcut.self, .toggleClipboardModeShortcut) ?? .toggleClipboardMode
        let decodedCPM = decode(Int.self, .autoTypeCPM) ?? AutoTypeConfiguration.defaultCPM
        config.autoTypeCPM = min(max(decodedCPM, AutoTypeConfiguration.cpmRange.lowerBound), AutoTypeConfiguration.cpmRange.upperBound)
        let decodedDelay = decode(TimeInterval.self, .autoTypeDelay) ?? AutoTypeConfiguration.defaultDelay
        config.autoTypeDelay = min(max(decodedDelay, AutoTypeConfiguration.delayRange.lowerBound), AutoTypeConfiguration.delayRange.upperBound)
        config.autoTypeShortcut = decode(KeyboardShortcut.self, .autoTypeShortcut) ?? .toggleAutoType

        let cameraModeEnabled = decode(Bool.self, .cameraModeEnabled) ?? false
        if let mode = decode(CaptureClipboardMode.self, .clipboardMode) {
            config.clipboardMode = (cameraModeEnabled || mode == .camera) ? .camera : mode
        } else {
            let extractModeEnabled = decode(Bool.self, .extractModeEnabled) ?? true
            config.clipboardMode = cameraModeEnabled ? .camera : (extractModeEnabled ? .ocrText : .image)
        }
        config.cameraModeEnabled = config.clipboardMode == .camera
        config.lastUsedCameraID = decode(String.self, .lastUsedCameraID)

        self.config = config
        self.hasInvalidFields = invalid
    }
}
