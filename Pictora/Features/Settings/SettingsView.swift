import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: AppPreferences
    let onShortcutChange: () -> Void
    let onLaunchAtLoginChange: (Bool) -> Void
    let onAIConnectionTest: () async -> String?
    let onAIEnabledChange: (Bool) -> Void

    @State private var aiTestMessage: String?
    @State private var aiTestSucceeded = false
    @State private var isTestingAIConnection = false
    @State private var previousAIEnabled = false

    private let rcloneValidator = RcloneConfigValidator()
    private let notificationService = UserNotificationService()

    private var isRcloneAvailable: Bool {
        rcloneValidator.isExecutableAvailable(at: preferences.rcloneExecutablePath)
    }

    private func chooseLocalSaveDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true

        if panel.runModal() == .OK, let url = panel.url {
            preferences.localSaveDirectory = url.path
        }
    }

    private func chooseRcloneExecutable() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            preferences.rcloneExecutablePath = url.path
        }
    }

    private func chooseRcloneConfigFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            preferences.rcloneConfigPath = url.path
        }
    }

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch at login", isOn: $preferences.launchAtLoginEnabled)
                Toggle("Start in minimal mode when launching at login", isOn: $preferences.startInMinimalModeWhenLaunchingAtLogin)
                    .disabled(!preferences.launchAtLoginEnabled)
            }

            Section("Notifications") {
                Toggle("Enable notifications", isOn: $preferences.notificationsEnabled)

                HStack {
                    Button("Open Notification Settings") {
                        notificationService.requestAuthorizationOrOpenSettings()
                    }
                    Button("Test Notification") {
                        notificationService.notifyTestMessage()
                    }
                    .disabled(!preferences.notificationsEnabled)
                }
                Text("If macOS has already asked before, this opens Notifications settings. Then select Pictora and enable Banners or Alerts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Shortcuts") {
                HStack {
                    Text("Capture region (OCR)")
                    Spacer()
                    ShortcutRecorderView(
                        shortcut: $preferences.regionCaptureShortcut,
                        onShortcutChange: onShortcutChange
                    )
                    .frame(width: 160)
                }

                HStack {
                    Text("Capture full screen (OCR)")
                    Spacer()
                    ShortcutRecorderView(
                        shortcut: $preferences.fullScreenCaptureShortcut,
                        onShortcutChange: onShortcutChange
                    )
                    .frame(width: 160)
                }

                HStack {
                    Text("Toggle clipboard mode")
                    Spacer()
                    ShortcutRecorderView(
                        shortcut: $preferences.toggleClipboardModeShortcut,
                        onShortcutChange: onShortcutChange
                    )
                    .frame(width: 160)
                }

                HStack {
                    Text("Toggle AI answer mode")
                    Spacer()
                    ShortcutRecorderView(
                        shortcut: $preferences.aiAnswerShortcut,
                        onShortcutChange: onShortcutChange
                    )
                    .frame(width: 160)
                }

                Text("Use at least 3 keys. Example: ⌘⇧1")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("AI Answer Mode") {
                TextField("OpenAI-compatible base URL", text: $preferences.aiAnswerBaseURL)
                TextField("Model", text: $preferences.aiAnswerModel)
                TextField("System prompt", text: $preferences.aiAnswerSystemPrompt)
                SecureField("API key", text: $preferences.aiAnswerAPIKey)

                HStack {
                    Button("Test Connection") {
                        Task {
                            isTestingAIConnection = true
                            let errorMessage = await onAIConnectionTest()
                            isTestingAIConnection = false
                            aiTestSucceeded = (errorMessage == nil)
                            aiTestMessage = errorMessage ?? "Connection successful"
                        }
                    }
                    .disabled(!preferences.isAIAnswerConfigComplete || isTestingAIConnection)

                    if isTestingAIConnection {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                Toggle("Enable AI Answer Mode", isOn: $preferences.aiAnswerModeEnabled)
                    .disabled(!preferences.isAIAnswerModeAvailable)

                if let aiTestMessage {
                    Text(aiTestMessage)
                        .font(.caption)
                        .foregroundStyle(aiTestSucceeded ? .green : .red)
                }
            }

            Section("Clipboard Mode") {
                Picker("Capture output", selection: $preferences.clipboardMode) {
                    Text("OCR text to clipboard").tag(CaptureClipboardMode.ocrText)
                    Text("Image to clipboard").tag(CaptureClipboardMode.image)
                }
                .pickerStyle(.segmented)

                Toggle("Store extracted text in history", isOn: $preferences.storeExtractedTextInHistory)
                    .disabled(preferences.clipboardMode != .ocrText)
            }

            Section("Local Storage") {
                HStack {
                    TextField("Save directory (leave empty for default)", text: $preferences.localSaveDirectory)
                    Button("Choose…") {
                        chooseLocalSaveDirectory()
                    }
                }
                Text("Default: ~/Pictures/Pictora")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Cloud Upload") {
                Toggle("Upload to cloud with rclone", isOn: $preferences.shouldUploadToCloud)
                HStack {
                    TextField("rclone executable path", text: $preferences.rcloneExecutablePath)
                    Button("Choose…") {
                        chooseRcloneExecutable()
                    }
                }
                HStack(spacing: 8) {
                    Image(systemName: isRcloneAvailable ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(isRcloneAvailable ? .green : .red)
                    Text(isRcloneAvailable ? "rclone executable found" : "rclone executable not found")
                        .font(.caption)
                        .foregroundStyle(isRcloneAvailable ? Color.secondary : .red)
                }
                HStack {
                    TextField("rclone config path", text: $preferences.rcloneConfigPath)
                    Button("Choose…") {
                        chooseRcloneConfigFile()
                    }
                }
                TextField("rclone remote path", text: $preferences.rcloneRemotePath)
            }
        }
        .padding()
        .frame(width: 560)
        .onChange(of: preferences.launchAtLoginEnabled) { _, newValue in
            onLaunchAtLoginChange(newValue)
        }
        .onChange(of: preferences.aiAnswerModeEnabled) { _, newValue in
            if newValue && !previousAIEnabled {
                previousAIEnabled = true
                onAIEnabledChange(true)
            } else if !newValue && previousAIEnabled {
                previousAIEnabled = false
                onAIEnabledChange(false)
            }
        }
    }
}
