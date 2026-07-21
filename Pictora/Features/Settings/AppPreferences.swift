import Foundation
import Combine

final class AppPreferences: ObservableObject {
    @Published var clipboardMode: CaptureClipboardMode { didSet { persist() } }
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
    @Published var aiAnswerBaseURL: String { didSet { handleAIConfigChange() } }
    @Published var aiAnswerModel: String { didSet { handleAIConfigChange() } }
    @Published var aiAnswerSystemPrompt: String { didSet { handleAIConfigChange() } }
    @Published var aiAnswerAPIKey: String { didSet { handleAIConfigChange() } }
    @Published var aiAnswerConnectionTestPassed: Bool { didSet { persist() } }
    @Published var aiAnswerModeEnabled: Bool { didSet { persist() } }
    @Published var aiAnswerShortcut: KeyboardShortcut { didSet { persist() } }
    @Published var autoTypeCPM: Int { didSet { persist() } }
    @Published var autoTypeDelay: TimeInterval { didSet { persist() } }
    @Published var autoTypeShortcut: KeyboardShortcut { didSet { persist() } }
    @Published var completedOnboarding: Bool { didSet { persist() } }

    private let configStore: AppConfigStore

    init(configStore: AppConfigStore = AppConfigStore()) {
        self.configStore = configStore
        let config = configStore.load()
        self.clipboardMode = config.clipboardMode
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
        self.aiAnswerBaseURL = config.aiAnswerBaseURL
        self.aiAnswerModel = config.aiAnswerModel
        self.aiAnswerSystemPrompt = config.aiAnswerSystemPrompt
        self.aiAnswerAPIKey = config.aiAnswerAPIKey
        self.aiAnswerConnectionTestPassed = config.aiAnswerConnectionTestPassed
        self.aiAnswerModeEnabled = config.aiAnswerModeEnabled
        self.aiAnswerShortcut = config.aiAnswerShortcut
        self.autoTypeCPM = config.autoTypeCPM
        self.autoTypeDelay = config.autoTypeDelay
        self.autoTypeShortcut = config.autoTypeShortcut
        self.completedOnboarding = config.completedOnboarding
    }

    var extractModeEnabled: Bool {
        clipboardMode == .ocrText
    }

    var isAIAnswerConfigComplete: Bool {
        !aiAnswerBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && !aiAnswerModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && !aiAnswerSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && !aiAnswerAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isAIAnswerBaseURLAndAPIKeyComplete: Bool {
        !aiAnswerBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && !aiAnswerAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isAIAnswerModeAvailable: Bool {
        isAIAnswerConfigComplete && aiAnswerConnectionTestPassed
    }

    func toggleClipboardMode() {
        clipboardMode.toggle()
    }

    private func persist() {
        configStore.save(
            AppConfig(
                clipboardMode: clipboardMode,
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
                aiAnswerBaseURL: aiAnswerBaseURL,
                aiAnswerModel: aiAnswerModel,
                aiAnswerSystemPrompt: aiAnswerSystemPrompt,
                aiAnswerAPIKey: aiAnswerAPIKey,
                aiAnswerConnectionTestPassed: aiAnswerConnectionTestPassed,
                aiAnswerModeEnabled: aiAnswerModeEnabled,
                aiAnswerShortcut: aiAnswerShortcut,
                autoTypeCPM: autoTypeCPM,
                autoTypeDelay: autoTypeDelay,
                autoTypeShortcut: autoTypeShortcut,
                completedOnboarding: completedOnboarding
            )
        )
    }

    private func handleAIConfigChange() {
        aiAnswerConnectionTestPassed = false
        aiAnswerModeEnabled = false
        persist()
    }
}
