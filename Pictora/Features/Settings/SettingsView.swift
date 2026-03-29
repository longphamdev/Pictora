import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: AppPreferences
    let onShortcutChange: () -> Void
    let onLaunchAtLoginChange: (Bool) -> Void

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
            }

            Section("Notifications") {
                HStack {
                    Button("Open Notification Settings") {
                        notificationService.requestAuthorizationOrOpenSettings()
                    }
                    Button("Test Notification") {
                        notificationService.notifyTestMessage()
                    }
                }
                Text("If macOS has already asked before, this opens Notifications settings. Then select Pictora and enable Banners or Alerts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Shortcut") {
                HStack {
                    Text("Capture shortcut")
                    Spacer()
                    ShortcutRecorderView(
                        shortcut: $preferences.keyboardShortcut,
                        onShortcutChange: onShortcutChange
                    )
                    .frame(width: 160)
                }
                Text("Use at least 3 keys. Example: ⌘⇧6")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Extraction") {
                Toggle("Enable Extract Mode", isOn: $preferences.extractModeEnabled)
                Toggle("Store extracted text in history", isOn: $preferences.storeExtractedTextInHistory)
                    .disabled(!preferences.extractModeEnabled)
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
        .frame(width: 520)
        .onChange(of: preferences.launchAtLoginEnabled) { _, newValue in
            onLaunchAtLoginChange(newValue)
        }
    }
}
