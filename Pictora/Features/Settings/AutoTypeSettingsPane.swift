import SwiftUI

struct AutoTypeSettingsPane: View {
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var controller: AutoTypeController
    @ObservedObject var registrationState: ShortcutRegistrationState
    let onShortcutChange: (KeyboardShortcut) -> Bool
    @State private var cpmText: String
    @State private var delayText: String

    init(
        preferences: AppPreferences,
        controller: AutoTypeController,
        registrationState: ShortcutRegistrationState,
        onShortcutChange: @escaping (KeyboardShortcut) -> Bool
    ) {
        self.preferences = preferences
        self.controller = controller
        self.registrationState = registrationState
        self.onShortcutChange = onShortcutChange
        _cpmText = State(initialValue: String(preferences.autoTypeCPM))
        _delayText = State(initialValue: String(preferences.autoTypeDelay))
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    Button("Refresh") {
                        controller.refreshClipboardPreview()
                    }
                    Button("Clear") {
                        controller.clearClipboard()
                    }
                    Spacer()
                    Text(previewSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ScrollView {
                    Text(controller.previewText ?? "Clipboard does not contain plain text.")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(controller.previewText == nil ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(10)
                }
                .frame(minHeight: 140, maxHeight: 220)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
            } header: {
                Label("Clipboard Preview", systemImage: "doc.on.clipboard")
            }

            Section {
                LabeledContent("Characters per minute") {
                    TextField("CPM", text: $cpmText)
                        .frame(width: 90)
                        .multilineTextAlignment(.trailing)
                        .onSubmit { commitCPM() }
                        .onChange(of: cpmText) { _, _ in commitCPM() }
                }
                LabeledContent("Start delay") {
                    HStack(spacing: 6) {
                        TextField("Delay", text: $delayText)
                            .frame(width: 90)
                            .multilineTextAlignment(.trailing)
                            .onSubmit { commitDelay() }
                            .onChange(of: delayText) { _, _ in commitDelay() }
                        Text("seconds")
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Toggle shortcut") {
                    ShortcutRecorderView(
                        shortcut: $preferences.autoTypeShortcut,
                        minimumModifierCount: 1,
                        onShortcutChange: onShortcutChange
                    )
                    .frame(width: 170)
                    .disabled(controller.isActive)
                }
                if let registrationError = registrationState.error {
                    Text(registrationError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Label("Typing", systemImage: "keyboard")
            } footer: {
                Text("Speed: 1–2000 CPM. Delay: 0–60 seconds. The shortcut uses at least one modifier.")
            }

            Section {
                HStack(spacing: 8) {
                    Button("Request") {
                        controller.requestAccessibilityAccess()
                    }
                    Button("Open Settings") {
                        controller.openAccessibilitySettings()
                    }
                    Button("Check") {
                        controller.refreshAccessibilityStatus()
                    }
                }
                SettingsStatusRow(
                    systemImage: controller.accessibilityStatus == .granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                    title: controller.accessibilityStatus == .granted ? "Granted" : "Required",
                    message: controller.accessibilityStatus == .granted
                        ? "Pictora can type into the focused application."
                        : "Grant Accessibility access before using Auto Type.",
                    tint: controller.accessibilityStatus == .granted ? .green : .orange
                )
            } header: {
                Label("Accessibility", systemImage: "hand.raised")
            }

            Section {
                SettingsStatusRow(
                    systemImage: controller.isActive ? "keyboard.badge.ellipsis" : "circle",
                    title: controller.statusText,
                    message: progressText,
                    tint: controller.isActive ? .accentColor : .secondary
                )
                ProgressView(value: controller.progress.fractionCompleted)
                    .disabled(controller.progress.totalCharacterCount == 0)
            } header: {
                Label("Run Status", systemImage: "waveform.path")
            }
        }
        .settingsPane()
        .onAppear {
            controller.refreshClipboardPreview()
            controller.refreshAccessibilityStatus()
        }
    }

    private func commitCPM() {
        guard let value = Int(cpmText) else { return }
        let clamped = min(max(value, AutoTypeConfiguration.cpmRange.lowerBound), AutoTypeConfiguration.cpmRange.upperBound)
        preferences.autoTypeCPM = clamped
        if clamped != value {
            cpmText = String(clamped)
        }
    }

    private func commitDelay() {
        guard let value = TimeInterval(delayText) else { return }
        let clamped = min(max(value, AutoTypeConfiguration.delayRange.lowerBound), AutoTypeConfiguration.delayRange.upperBound)
        preferences.autoTypeDelay = clamped
        if clamped != value {
            delayText = String(clamped)
        }
    }

    private var previewSummary: String {
        guard let text = controller.previewText else { return "Empty" }
        return "\(text.count) characters"
    }

    private var progressText: String {
        let progress = controller.progress
        guard progress.totalCharacterCount > 0 else { return "No active typing progress." }
        return "\(progress.emittedCharacterCount) of \(progress.totalCharacterCount) characters"
    }
}
