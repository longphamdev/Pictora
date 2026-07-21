import Combine
import Foundation

protocol AutoTypeClipboardServicing: AnyObject {
    func readPlainText() -> String?
    func clear()
}

extension ClipboardService: AutoTypeClipboardServicing {}

@MainActor
final class AutoTypeController: ObservableObject {
    @Published private(set) var runState: AutoTypeRunState = .idle
    @Published private(set) var progress: AutoTypeProgress = .zero
    @Published private(set) var clipboardPreview: AutoTypeClipboardPreview = .empty
    @Published private(set) var accessibilityStatus: AccessibilityPermissionService.Status
    @Published private(set) var activeConfiguration: AutoTypeConfiguration?

    private let clipboardService: AutoTypeClipboardServicing
    private let permissionService: AccessibilityPermissionServicing
    private let engine: TypingEngineType
    private let injector: TextInjecting
    private let soundPlayer: TypingSoundPlaying
    private var runID = UUID()

    convenience init(clipboardService: AutoTypeClipboardServicing) {
        self.init(
            clipboardService: clipboardService,
            permissionService: AccessibilityPermissionService(),
            engine: TypingEngine(),
            injector: (try? CGEventTextInjector()) ?? UnavailableTextInjector(),
            soundPlayer: TypingSoundPlayer()
        )
    }

    init(
        clipboardService: AutoTypeClipboardServicing,
        permissionService: AccessibilityPermissionServicing,
        engine: TypingEngineType,
        injector: TextInjecting,
        soundPlayer: TypingSoundPlaying
    ) {
        self.clipboardService = clipboardService
        self.permissionService = permissionService
        self.engine = engine
        self.injector = injector
        self.soundPlayer = soundPlayer
        accessibilityStatus = permissionService.currentStatus()
        refreshClipboardPreview()
    }

    var isActive: Bool {
        runState.isActive
    }

    var statusText: String {
        runState.statusText
    }

    var previewText: String? {
        clipboardPreview.text
    }

    func toggleTyping(
        cpm: Int = AutoTypeConfiguration.defaultCPM,
        delay: TimeInterval = AutoTypeConfiguration.defaultDelay
    ) {
        if isActive {
            stopTyping()
        } else {
            startTyping(cpm: cpm, delay: delay)
        }
    }

    func startTyping(
        cpm: Int = AutoTypeConfiguration.defaultCPM,
        delay: TimeInterval = AutoTypeConfiguration.defaultDelay
    ) {
        guard !isActive else { return }

        progress = .zero
        activeConfiguration = nil
        let sourceText = clipboardService.readPlainText()
        clipboardPreview = sourceText.map(AutoTypeClipboardPreview.text) ?? .empty

        let configuration: AutoTypeConfiguration
        do {
            configuration = try AutoTypeConfiguration(
                sourceText: sourceText ?? "",
                cpm: cpm,
                startDelaySeconds: delay
            )
        } catch {
            fail(with: error)
            return
        }

        accessibilityStatus = permissionService.currentStatus()
        if accessibilityStatus != .granted {
            _ = permissionService.requestAccess()
            accessibilityStatus = permissionService.currentStatus()
        }
        guard accessibilityStatus == .granted else {
            fail(with: AutoTypeControllerError.accessibilityPermissionRequired)
            return
        }

        let runID = UUID()
        self.runID = runID
        activeConfiguration = configuration
        progress = AutoTypeProgress(
            emittedCharacterCount: 0,
            totalCharacterCount: configuration.characterCount
        )
        runState = configuration.startDelaySeconds > 0 ? .waiting : .typing
        soundPlayer.playStart()

        engine.start(
            configuration: configuration,
            onBeginTyping: { [weak self] in
                await self?.beginTyping(runID: runID)
            },
            onCharacter: { [weak self] character in
                guard let self else { return }
                try await self.inject(character: character, runID: runID)
            },
            onComplete: { [weak self] in
                await self?.complete(runID: runID)
            },
            onError: { [weak self] error in
                await self?.fail(with: error, runID: runID)
            }
        )
    }

    func stopTyping() {
        guard isActive else { return }

        runID = UUID()
        engine.stop()
        activeConfiguration = nil
        runState = .stopped
        soundPlayer.playStop()
    }

    func refreshClipboardPreview() {
        if let text = clipboardService.readPlainText() {
            clipboardPreview = .text(text)
        } else {
            clipboardPreview = .empty
        }
    }

    func clearClipboard() {
        clipboardService.clear()
        clipboardPreview = .empty
    }

    func refreshAccessibilityStatus() {
        accessibilityStatus = permissionService.currentStatus()
    }

    func requestAccessibilityAccess() {
        _ = permissionService.requestAccess()
        refreshAccessibilityStatus()
    }

    func openAccessibilitySettings() {
        permissionService.openSystemSettings()
    }

    private func beginTyping(runID: UUID) {
        guard self.runID == runID, isActive else { return }
        runState = .typing
    }

    private func inject(character: Character, runID: UUID) throws {
        guard self.runID == runID, isActive else {
            throw CancellationError()
        }

        try injector.type(character: character)
        progress = AutoTypeProgress(
            emittedCharacterCount: progress.emittedCharacterCount + 1,
            totalCharacterCount: progress.totalCharacterCount
        )
    }

    private func complete(runID: UUID) {
        guard self.runID == runID, isActive else { return }

        activeConfiguration = nil
        runState = .completed
        soundPlayer.playComplete()
    }

    private func fail(with error: Error, runID: UUID? = nil) {
        if let runID, self.runID != runID {
            return
        }

        if isActive {
            engine.stop()
        }
        activeConfiguration = nil
        runState = .failed(error.localizedDescription)
    }
}

enum AutoTypeControllerError: LocalizedError, Equatable {
    case accessibilityPermissionRequired

    var errorDescription: String? {
        "Accessibility permission is required to type into the focused application."
    }
}
