import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var autoTypeController: AutoTypeController
    let historyStore: CaptureHistoryStore
    let annotationCoordinator: AnnotationCoordinator
    @ObservedObject var shortcutRegistrationState: ShortcutRegistrationState
    let onShortcutChange: (ShortcutAction, KeyboardShortcut) -> Bool
    let onLaunchAtLoginChange: (Bool) -> Void
    let onOpenAnnotation: () -> Void

    @State private var selectedTab: SettingsTab

    private let rcloneValidator = RcloneConfigValidator()
    private let notificationService = UserNotificationService()

    init(
        preferences: AppPreferences,
        autoTypeController: AutoTypeController,
        historyStore: CaptureHistoryStore,
        annotationCoordinator: AnnotationCoordinator,
        selectedTab: SettingsTab = .general,
        shortcutRegistrationState: ShortcutRegistrationState,
        onShortcutChange: @escaping (ShortcutAction, KeyboardShortcut) -> Bool,
        onLaunchAtLoginChange: @escaping (Bool) -> Void,
        onOpenAnnotation: @escaping () -> Void
    ) {
        self.preferences = preferences
        self.autoTypeController = autoTypeController
        self.historyStore = historyStore
        self.annotationCoordinator = annotationCoordinator
        self.shortcutRegistrationState = shortcutRegistrationState
        self.onShortcutChange = onShortcutChange
        self.onLaunchAtLoginChange = onLaunchAtLoginChange
        self.onOpenAnnotation = onOpenAnnotation
        _selectedTab = State(initialValue: selectedTab)
    }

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
        TabView(selection: $selectedTab) {
            generalPane
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)

            capturePane
                .tabItem { Label("Capture", systemImage: "camera.viewfinder") }
                .tag(SettingsTab.capture)

            AutoTypeSettingsPane(
                preferences: preferences,
                controller: autoTypeController,
                registrationState: shortcutRegistrationState,
                onShortcutChange: { shortcut in
                    onShortcutChange(.toggleAutoType, shortcut)
                }
            )
                .tabItem { Label("Auto Type", systemImage: "keyboard") }
                .tag(SettingsTab.autoType)

            storagePane
                .tabItem { Label("Storage", systemImage: "externaldrive") }
                .tag(SettingsTab.storage)

            annotationPane
                .tabItem { Label("Annotation", systemImage: "pencil.and.outline") }
                .tag(SettingsTab.annotation)
        }
        .padding(20)
        .frame(width: 640)
        .frame(minHeight: 520)
        .onChange(of: preferences.launchAtLoginEnabled) { _, newValue in
            onLaunchAtLoginChange(newValue)
        }
    }

    private var generalPane: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: $preferences.launchAtLoginEnabled)
                Toggle("Start in minimal mode when launching at login", isOn: $preferences.startInMinimalModeWhenLaunchingAtLogin)
                    .disabled(!preferences.launchAtLoginEnabled)
            } header: {
                Label("Startup", systemImage: "power")
            } footer: {
                Text("Minimal mode keeps Pictora in the menu bar when macOS starts.")
            }

            Section {
                Toggle("Enable notifications", isOn: $preferences.notificationsEnabled)

                HStack(spacing: 8) {
                    Button {
                        notificationService.requestAuthorizationOrOpenSettings()
                    } label: {
                        Label("Open Settings", systemImage: "bell.badge")
                    }

                    Button {
                        notificationService.notifyTestMessage()
                    } label: {
                        Label("Test", systemImage: "paperplane")
                    }
                    .disabled(!preferences.notificationsEnabled)
                }
            } header: {
                Label("Notifications", systemImage: "bell")
            } footer: {
                Text("If macOS has already asked before, open Notifications settings, select Pictora, then enable Banners or Alerts.")
            }
        }
        .settingsPane()
    }

    private var capturePane: some View {
        Form {
            Section {
                Picker("Capture mode", selection: $preferences.clipboardMode) {
                    Text("OCR text").tag(CaptureClipboardMode.ocrText)
                    Text("Image").tag(CaptureClipboardMode.image)
                    Text("Camera").tag(CaptureClipboardMode.camera)
                }
                .pickerStyle(.segmented)

                Toggle("Store extracted text in history", isOn: $preferences.storeExtractedTextInHistory)
                    .disabled(preferences.clipboardMode != .ocrText)
            } header: {
                Label("Clipboard Mode", systemImage: "doc.on.clipboard")
            } footer: {
                Text("OCR mode copies recognized text immediately. Image and Camera modes copy the captured bitmap; Camera mode asks you to take a photo with an iPhone or iPad.")
            }

            Section {
                shortcutRow("Capture region (OCR)", action: .captureRegion, shortcut: $preferences.regionCaptureShortcut)
                shortcutRow("Capture full screen (OCR)", action: .captureFullScreen, shortcut: $preferences.fullScreenCaptureShortcut)
                shortcutRow("Cycle capture mode", action: .toggleClipboardMode, shortcut: $preferences.toggleClipboardModeShortcut)
                if let registrationError = shortcutRegistrationState.error {
                    Text(registrationError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Label("Shortcuts", systemImage: "keyboard")
            } footer: {
                Text("Use at least two modifiers. Example: Command-Shift-1.")
            }
        }
        .settingsPane()
    }

    private var storagePane: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    TextField("Save directory (leave empty for default)", text: $preferences.localSaveDirectory)
                    Button {
                        chooseLocalSaveDirectory()
                    } label: {
                        Label("Choose", systemImage: "folder")
                    }
                    .labelStyle(.iconOnly)
                    .help("Choose save directory")
                }
            } header: {
                Label("Local Storage", systemImage: "folder")
            } footer: {
                Text("Default: ~/Pictures/Pictora")
            }

            Section {
                Toggle("Upload to cloud with rclone", isOn: $preferences.shouldUploadToCloud)

                HStack(spacing: 8) {
                    TextField("rclone executable path", text: $preferences.rcloneExecutablePath)
                    Button {
                        chooseRcloneExecutable()
                    } label: {
                        Label("Choose", systemImage: "terminal")
                    }
                    .labelStyle(.iconOnly)
                    .help("Choose rclone executable")
                }
                .disabled(!preferences.shouldUploadToCloud)

                SettingsStatusRow(
                    systemImage: isRcloneAvailable ? "checkmark.circle.fill" : "xmark.circle.fill",
                    title: isRcloneAvailable ? "Executable found" : "Executable missing",
                    message: preferences.rcloneExecutablePath,
                    tint: isRcloneAvailable ? .green : .red
                )

                HStack(spacing: 8) {
                    TextField("rclone config path", text: $preferences.rcloneConfigPath)
                    Button {
                        chooseRcloneConfigFile()
                    } label: {
                        Label("Choose", systemImage: "doc")
                    }
                    .labelStyle(.iconOnly)
                    .help("Choose rclone config file")
                }
                .disabled(!preferences.shouldUploadToCloud)

                TextField("rclone remote path", text: $preferences.rcloneRemotePath)
                    .disabled(!preferences.shouldUploadToCloud)
            } header: {
                Label("Cloud Upload", systemImage: "cloud")
            } footer: {
                Text("Cloud fields stay editable only when rclone upload is enabled.")
            }
        }
        .settingsPane()
    }

    private var annotationPane: some View {
        AnnotationSettingsPane(
            coordinator: annotationCoordinator,
            onOpenEditor: onOpenAnnotation
        )
    }

    private func shortcutRow(
        _ title: String,
        action: ShortcutAction,
        shortcut: Binding<KeyboardShortcut>
    ) -> some View {
        LabeledContent(title) {
            ShortcutRecorderView(
                shortcut: shortcut,
                minimumModifierCount: action.minimumModifierCount,
                onShortcutChange: { newShortcut in
                    onShortcutChange(action, newShortcut)
                }
            )
            .frame(width: 170)
        }
    }
}

enum SettingsTab: Hashable {
    case general
    case capture
    case autoType
    case storage
    case annotation
}

struct SettingsStatusRow: View {
    let systemImage: String
    let title: String
    let message: String
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(message.isEmpty ? "No path configured." : message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
        .padding(.vertical, 2)
    }
}

extension View {
    func settingsPane() -> some View {
        self
            .formStyle(.grouped)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
