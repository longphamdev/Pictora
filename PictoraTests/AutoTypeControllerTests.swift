import XCTest
@testable import Pictora

@MainActor
final class AutoTypeControllerTests: XCTestCase {
    func testInitialRefreshAndClearPreview() {
        let clipboard = ClipboardMock(text: "initial")
        let harness = makeHarness(clipboard: clipboard)

        XCTAssertEqual(harness.controller.previewText, "initial")
        clipboard.text = "updated"
        harness.controller.refreshClipboardPreview()
        XCTAssertEqual(harness.controller.previewText, "updated")

        harness.controller.clearClipboard()
        XCTAssertEqual(clipboard.clearCount, 1)
        XCTAssertNil(harness.controller.previewText)
    }

    func testStartSnapshotsClipboardAndPreservesExactMultilineText() async throws {
        let source = "  first\n\nsecond\tline  "
        let clipboard = ClipboardMock(text: source)
        let harness = makeHarness(clipboard: clipboard)

        harness.controller.startTyping(cpm: 456, delay: 1.25)
        let configuration = try XCTUnwrap(harness.engine.configuration)
        clipboard.text = "replacement"

        XCTAssertEqual(configuration.sourceText, source)
        XCTAssertEqual(configuration.cpm, 456)
        XCTAssertEqual(configuration.startDelaySeconds, 1.25)
        XCTAssertEqual(harness.controller.activeConfiguration, configuration)
        XCTAssertEqual(harness.sound.startCount, 1)
        XCTAssertEqual(harness.controller.runState, .waiting)

        await harness.engine.begin()
        for character in source {
            try await harness.engine.emit(character)
        }

        XCTAssertEqual(String(harness.injector.characters), source)
        XCTAssertEqual(harness.controller.progress.emittedCharacterCount, source.count)
        XCTAssertEqual(harness.controller.previewText, source)
    }

    func testWhitespaceOnlyClipboardIsRejected() {
        let harness = makeHarness(clipboard: ClipboardMock(text: " \n\t "))

        harness.controller.startTyping()

        XCTAssertNil(harness.engine.configuration)
        XCTAssertNil(harness.controller.activeConfiguration)
        XCTAssertEqual(harness.sound.startCount, 0)
        XCTAssertEqual(harness.controller.runState, .failed(AutoTypeValidationError.emptyClipboard.localizedDescription))
    }

    func testValidationFailureResetsPreviousProgress() async throws {
        let clipboard = ClipboardMock(text: "ok")
        let harness = makeHarness(clipboard: clipboard)

        harness.controller.startTyping()
        await harness.engine.begin()
        try await harness.engine.emit("o")
        XCTAssertEqual(harness.controller.progress.emittedCharacterCount, 1)

        harness.controller.stopTyping()
        clipboard.text = " \n\t "
        harness.controller.startTyping()

        XCTAssertEqual(harness.controller.progress, .zero)
        XCTAssertEqual(harness.controller.runState, .failed(AutoTypeValidationError.emptyClipboard.localizedDescription))
    }

    func testDeniedPermissionRequestsAndFailsWithoutStarting() {
        let permission = PermissionMock(statuses: [.denied, .denied])
        let harness = makeHarness(permission: permission)

        harness.controller.startTyping()

        XCTAssertEqual(permission.requestCount, 1)
        XCTAssertNil(harness.engine.configuration)
        XCTAssertEqual(harness.sound.startCount, 0)
        XCTAssertEqual(
            harness.controller.runState,
            .failed(AutoTypeControllerError.accessibilityPermissionRequired.localizedDescription)
        )
    }

    func testManualStopStopsEngineAndPlaysOnlyStopSound() {
        let harness = makeHarness()

        harness.controller.startTyping()
        harness.controller.stopTyping()

        XCTAssertEqual(harness.engine.stopCount, 1)
        XCTAssertNil(harness.controller.activeConfiguration)
        XCTAssertEqual(harness.controller.runState, .stopped)
        XCTAssertEqual(harness.sound.startCount, 1)
        XCTAssertEqual(harness.sound.stopCount, 1)
        XCTAssertEqual(harness.sound.completeCount, 0)
    }

    func testNaturalCompletionPlaysOnlyCompletionSound() async {
        let harness = makeHarness()

        harness.controller.startTyping()
        await harness.engine.complete()

        XCTAssertNil(harness.controller.activeConfiguration)
        XCTAssertEqual(harness.controller.runState, .completed)
        XCTAssertEqual(harness.sound.startCount, 1)
        XCTAssertEqual(harness.sound.stopCount, 0)
        XCTAssertEqual(harness.sound.completeCount, 1)
    }

    func testInjectionFailureStopsRunWithoutCompletionSound() async {
        let injector = InjectorMock(error: InjectionFailure.failed)
        let harness = makeHarness(injector: injector)

        harness.controller.startTyping()
        await harness.engine.begin()
        await harness.engine.emitHandlingError("t")

        XCTAssertEqual(harness.engine.stopCount, 1)
        XCTAssertEqual(harness.controller.progress.emittedCharacterCount, 0)
        XCTAssertEqual(harness.controller.runState, .failed(InjectionFailure.failed.localizedDescription))
        XCTAssertEqual(harness.sound.completeCount, 0)
    }

    func testPreviewChangesDoNotChangeActiveSnapshot() {
        let clipboard = ClipboardMock(text: "snapshot")
        let harness = makeHarness(clipboard: clipboard)

        harness.controller.startTyping()
        clipboard.text = "new preview"
        harness.controller.refreshClipboardPreview()

        XCTAssertEqual(harness.controller.previewText, "new preview")
        XCTAssertEqual(harness.controller.activeConfiguration?.sourceText, "snapshot")

        harness.controller.clearClipboard()
        XCTAssertNil(harness.controller.previewText)
        XCTAssertEqual(harness.controller.activeConfiguration?.sourceText, "snapshot")
    }

    private func makeHarness(
        clipboard: ClipboardMock = ClipboardMock(text: "text"),
        permission: PermissionMock? = nil,
        injector: InjectorMock = InjectorMock()
    ) -> Harness {
        let permission = permission ?? PermissionMock(statuses: [.granted])
        let engine = EngineMock()
        let sound = SoundMock()
        let controller = AutoTypeController(
            clipboardService: clipboard,
            permissionService: permission,
            engine: engine,
            injector: injector,
            soundPlayer: sound
        )
        return Harness(
            controller: controller,
            clipboard: clipboard,
            permission: permission,
            engine: engine,
            injector: injector,
            sound: sound
        )
    }
}

@MainActor
private struct Harness {
    let controller: AutoTypeController
    let clipboard: ClipboardMock
    let permission: PermissionMock
    let engine: EngineMock
    let injector: InjectorMock
    let sound: SoundMock
}

private final class ClipboardMock: AutoTypeClipboardServicing {
    var text: String?
    private(set) var clearCount = 0

    init(text: String?) {
        self.text = text
    }

    func readPlainText() -> String? {
        text
    }

    func clear() {
        clearCount += 1
        text = nil
    }
}

@MainActor
private final class PermissionMock: AccessibilityPermissionServicing {
    private var statuses: [AccessibilityPermissionService.Status]
    private(set) var requestCount = 0
    private(set) var openSettingsCount = 0

    init(statuses: [AccessibilityPermissionService.Status]) {
        self.statuses = statuses
    }

    func currentStatus() -> AccessibilityPermissionService.Status {
        if statuses.count > 1 {
            return statuses.removeFirst()
        }
        return statuses.first ?? .denied
    }

    func requestAccess() -> Bool {
        requestCount += 1
        return currentStatus() == .granted
    }

    func openSystemSettings() {
        openSettingsCount += 1
    }
}

private final class EngineMock: TypingEngineType {
    private(set) var configuration: AutoTypeConfiguration?
    private(set) var stopCount = 0
    private var onBeginTyping: (@Sendable () async -> Void)?
    private var onCharacter: (@Sendable (Character) async throws -> Void)?
    private var onComplete: (@Sendable () async -> Void)?
    private var onError: (@Sendable (Error) async -> Void)?

    func start(
        configuration: AutoTypeConfiguration,
        onBeginTyping: @escaping @Sendable () async -> Void,
        onCharacter: @escaping @Sendable (Character) async throws -> Void,
        onComplete: @escaping @Sendable () async -> Void,
        onError: @escaping @Sendable (Error) async -> Void
    ) {
        self.configuration = configuration
        self.onBeginTyping = onBeginTyping
        self.onCharacter = onCharacter
        self.onComplete = onComplete
        self.onError = onError
    }

    func stop() {
        stopCount += 1
    }

    func begin() async {
        await onBeginTyping?()
    }

    func emit(_ character: Character) async throws {
        try await onCharacter?(character)
    }

    func emitHandlingError(_ character: Character) async {
        do {
            try await onCharacter?(character)
        } catch {
            await onError?(error)
        }
    }

    func complete() async {
        await onComplete?()
    }
}

private final class InjectorMock: TextInjecting {
    private(set) var characters: [Character] = []
    private let error: Error?

    init(error: Error? = nil) {
        self.error = error
    }

    func type(character: Character) throws {
        if let error { throw error }
        characters.append(character)
    }
}

private final class SoundMock: TypingSoundPlaying {
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var completeCount = 0

    func playStart() {
        startCount += 1
    }

    func playStop() {
        stopCount += 1
    }

    func playComplete() {
        completeCount += 1
    }
}

private enum InjectionFailure: LocalizedError {
    case failed

    var errorDescription: String? {
        "Injection failed"
    }
}
