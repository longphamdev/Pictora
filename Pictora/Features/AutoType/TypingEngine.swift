import Foundation

protocol TypingEngineType: AnyObject {
    func start(
        configuration: AutoTypeConfiguration,
        onBeginTyping: @escaping @Sendable () async -> Void,
        onCharacter: @escaping @Sendable (Character) async throws -> Void,
        onComplete: @escaping @Sendable () async -> Void,
        onError: @escaping @Sendable (Error) async -> Void
    )

    func stop()
}

final class TypingEngine: TypingEngineType {
    typealias SleepFunction = @Sendable (UInt64) async throws -> Void

    private let sleepFunction: SleepFunction
    private var task: Task<Void, Never>?
    private var sessionID = UUID()

    init(
        sleepFunction: @escaping SleepFunction = { nanoseconds in
            try await Task.sleep(nanoseconds: nanoseconds)
        }
    ) {
        self.sleepFunction = sleepFunction
    }

    func start(
        configuration: AutoTypeConfiguration,
        onBeginTyping: @escaping @Sendable () async -> Void,
        onCharacter: @escaping @Sendable (Character) async throws -> Void,
        onComplete: @escaping @Sendable () async -> Void,
        onError: @escaping @Sendable (Error) async -> Void
    ) {
        stop()

        let sessionID = UUID()
        self.sessionID = sessionID
        let characters = Array(configuration.sourceText)
        let characterInterval = Self.nanoseconds(seconds: 60 / Double(configuration.cpm))
        let startDelay = Self.nanoseconds(seconds: configuration.startDelaySeconds)
        let sleepFunction = self.sleepFunction

        task = Task { [weak self] in
            do {
                try Task.checkCancellation()
                guard self?.sessionID == sessionID else { return }

                if startDelay > 0 {
                    try await sleepFunction(startDelay)
                    try Task.checkCancellation()
                    guard self?.sessionID == sessionID else { return }
                }

                await onBeginTyping()
                try Task.checkCancellation()
                guard self?.sessionID == sessionID else { return }

                for (index, character) in characters.enumerated() {
                    try Task.checkCancellation()
                    guard self?.sessionID == sessionID else { return }

                    if index > 0 {
                        try await sleepFunction(characterInterval)
                        try Task.checkCancellation()
                        guard self?.sessionID == sessionID else { return }
                    }

                    try await onCharacter(character)
                    try Task.checkCancellation()
                    guard self?.sessionID == sessionID else { return }
                }

                await onComplete()
            } catch is CancellationError {
                return
            } catch {
                guard self?.sessionID == sessionID, !Task.isCancelled else { return }
                await onError(error)
            }
        }
    }

    func stop() {
        sessionID = UUID()
        task?.cancel()
        task = nil
    }

    private static func nanoseconds(seconds: TimeInterval) -> UInt64 {
        UInt64((seconds * 1_000_000_000).rounded())
    }

    deinit {
        task?.cancel()
    }
}
