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

    var version: Int = 3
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
    var aiAnswerBaseURL: String = ""
    var aiAnswerModel: String = ""
    var aiAnswerSystemPrompt: String = ""
    var aiAnswerAPIKey: String = ""
    var aiAnswerConnectionTestPassed: Bool = false
    var aiAnswerModeEnabled: Bool = false
    var aiAnswerShortcut: KeyboardShortcut = .toggleAIAnswerMode
    var autoTypeCPM: Int = AutoTypeConfiguration.defaultCPM
    var autoTypeDelay: TimeInterval = AutoTypeConfiguration.defaultDelay
    var autoTypeShortcut: KeyboardShortcut = .toggleAutoType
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
        case aiAnswerBaseURL
        case aiAnswerModel
        case aiAnswerSystemPrompt
        case aiAnswerAPIKey
        case aiAnswerConnectionTestPassed
        case aiAnswerModeEnabled
        case aiAnswerShortcut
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
        aiAnswerBaseURL: String = "",
        aiAnswerModel: String = "",
        aiAnswerSystemPrompt: String = "",
        aiAnswerAPIKey: String = "",
        aiAnswerConnectionTestPassed: Bool = false,
        aiAnswerModeEnabled: Bool = false,
        aiAnswerShortcut: KeyboardShortcut = .toggleAIAnswerMode,
        autoTypeCPM: Int = AutoTypeConfiguration.defaultCPM,
        autoTypeDelay: TimeInterval = AutoTypeConfiguration.defaultDelay,
        autoTypeShortcut: KeyboardShortcut = .toggleAutoType,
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
        self.aiAnswerBaseURL = aiAnswerBaseURL
        self.aiAnswerModel = aiAnswerModel
        self.aiAnswerSystemPrompt = aiAnswerSystemPrompt
        self.aiAnswerAPIKey = aiAnswerAPIKey
        self.aiAnswerConnectionTestPassed = aiAnswerConnectionTestPassed
        self.aiAnswerModeEnabled = aiAnswerModeEnabled
        self.aiAnswerShortcut = aiAnswerShortcut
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
        aiAnswerBaseURL = try container.decodeIfPresent(String.self, forKey: .aiAnswerBaseURL) ?? ""
        aiAnswerModel = try container.decodeIfPresent(String.self, forKey: .aiAnswerModel) ?? ""
        aiAnswerSystemPrompt = try container.decodeIfPresent(String.self, forKey: .aiAnswerSystemPrompt) ?? ""
        aiAnswerAPIKey = try container.decodeIfPresent(String.self, forKey: .aiAnswerAPIKey) ?? ""
        aiAnswerConnectionTestPassed = try container.decodeIfPresent(Bool.self, forKey: .aiAnswerConnectionTestPassed) ?? false
        aiAnswerModeEnabled = try container.decodeIfPresent(Bool.self, forKey: .aiAnswerModeEnabled) ?? false
        aiAnswerShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .aiAnswerShortcut) ?? .toggleAIAnswerMode
        let decodedCPM = try container.decodeIfPresent(Int.self, forKey: .autoTypeCPM) ?? AutoTypeConfiguration.defaultCPM
        autoTypeCPM = min(max(decodedCPM, AutoTypeConfiguration.cpmRange.lowerBound), AutoTypeConfiguration.cpmRange.upperBound)
        let decodedDelay = try container.decodeIfPresent(TimeInterval.self, forKey: .autoTypeDelay) ?? AutoTypeConfiguration.defaultDelay
        autoTypeDelay = min(max(decodedDelay, AutoTypeConfiguration.delayRange.lowerBound), AutoTypeConfiguration.delayRange.upperBound)
        autoTypeShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .autoTypeShortcut) ?? .toggleAutoType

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
        try container.encode(aiAnswerBaseURL, forKey: .aiAnswerBaseURL)
        try container.encode(aiAnswerModel, forKey: .aiAnswerModel)
        try container.encode(aiAnswerSystemPrompt, forKey: .aiAnswerSystemPrompt)
        try container.encode(aiAnswerAPIKey, forKey: .aiAnswerAPIKey)
        try container.encode(aiAnswerConnectionTestPassed, forKey: .aiAnswerConnectionTestPassed)
        try container.encode(aiAnswerModeEnabled, forKey: .aiAnswerModeEnabled)
        try container.encode(aiAnswerShortcut, forKey: .aiAnswerShortcut)
        try container.encode(autoTypeCPM, forKey: .autoTypeCPM)
        try container.encode(autoTypeDelay, forKey: .autoTypeDelay)
        try container.encode(autoTypeShortcut, forKey: .autoTypeShortcut)
        try container.encode(completedOnboarding, forKey: .completedOnboarding)
    }
}
