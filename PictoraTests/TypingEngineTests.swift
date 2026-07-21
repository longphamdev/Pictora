import Foundation
import XCTest
@testable import Pictora

final class TypingEngineTests: XCTestCase {
    func testOrderingIntervalsAndCompletion() async throws {
        let sleeps = ValueRecorder<UInt64>()
        let events = ValueRecorder<String>()
        let completed = expectation(description: "completed")
        let configuration = try AutoTypeConfiguration(sourceText: "A😀B", cpm: 120)
        let engine = TypingEngine { nanoseconds in
            await sleeps.append(nanoseconds)
        }

        engine.start(
            configuration: configuration,
            onBeginTyping: { await events.append("begin") },
            onCharacter: { await events.append(String($0)) },
            onComplete: {
                await events.append("complete")
                completed.fulfill()
            },
            onError: { error in
                XCTFail("Unexpected error: \(error)")
            }
        )

        await fulfillment(of: [completed], timeout: 1)
        let recordedEvents = await events.values
        let recordedSleeps = await sleeps.values
        XCTAssertEqual(recordedEvents, ["begin", "A", "😀", "B", "complete"])
        XCTAssertEqual(recordedSleeps, [500_000_000, 500_000_000])
    }

    func testStartDelayPrecedesBeginAndFirstCharacter() async throws {
        let sleeper = ManualSleeper()
        let events = ValueRecorder<String>()
        let completed = expectation(description: "completed")
        let configuration = try AutoTypeConfiguration(sourceText: "AB", cpm: 60, startDelaySeconds: 2)
        let engine = TypingEngine { nanoseconds in
            try await sleeper.sleep(nanoseconds: nanoseconds)
        }

        engine.start(
            configuration: configuration,
            onBeginTyping: { await events.append("begin") },
            onCharacter: { await events.append(String($0)) },
            onComplete: { completed.fulfill() },
            onError: { error in XCTFail("Unexpected error: \(error)") }
        )

        await sleeper.waitForCount(1)
        let initialSleeps = await sleeper.pendingNanoseconds
        let initialEvents = await events.values
        XCTAssertEqual(initialSleeps, [2_000_000_000])
        XCTAssertEqual(initialEvents, [])
        await sleeper.releaseFirst()
        await sleeper.waitForCount(1)
        let begunEvents = await events.values
        let intervalSleeps = await sleeper.pendingNanoseconds
        XCTAssertEqual(begunEvents, ["begin", "A"])
        XCTAssertEqual(intervalSleeps, [1_000_000_000])
        await sleeper.releaseFirst()
        await fulfillment(of: [completed], timeout: 1)
        let completedEvents = await events.values
        XCTAssertEqual(completedEvents, ["begin", "A", "B"])
    }

    func testStopDuringStartDelaySuppressesCallbacks() async throws {
        let sleeper = ManualSleeper()
        let events = ValueRecorder<String>()
        let configuration = try AutoTypeConfiguration(sourceText: "AB", startDelaySeconds: 1)
        let engine = TypingEngine { nanoseconds in
            try await sleeper.sleep(nanoseconds: nanoseconds)
        }

        engine.start(
            configuration: configuration,
            onBeginTyping: { await events.append("begin") },
            onCharacter: { await events.append(String($0)) },
            onComplete: { await events.append("complete") },
            onError: { _ in await events.append("error") }
        )

        await sleeper.waitForCount(1)
        engine.stop()
        await sleeper.waitForCount(0)
        await Task.yield()
        let recordedEvents = await events.values
        XCTAssertEqual(recordedEvents, [])
    }

    func testStopDuringTypingSuppressesRemainingCharactersAndCompletion() async throws {
        let sleeper = ManualSleeper()
        let events = ValueRecorder<String>()
        let firstCharacter = expectation(description: "first character")
        let configuration = try AutoTypeConfiguration(sourceText: "ABC", cpm: 60)
        let engine = TypingEngine { nanoseconds in
            try await sleeper.sleep(nanoseconds: nanoseconds)
        }

        engine.start(
            configuration: configuration,
            onBeginTyping: { await events.append("begin") },
            onCharacter: { character in
                await events.append(String(character))
                if character == "A" { firstCharacter.fulfill() }
            },
            onComplete: { await events.append("complete") },
            onError: { _ in await events.append("error") }
        )

        await fulfillment(of: [firstCharacter], timeout: 1)
        await sleeper.waitForCount(1)
        engine.stop()
        await sleeper.waitForCount(0)
        await Task.yield()
        let recordedEvents = await events.values
        XCTAssertEqual(recordedEvents, ["begin", "A"])
    }

    func testRestartSuppressesStaleCallbacksWhenSleeperIgnoresCancellation() async throws {
        let sleeper = CancellationIgnoringSleeper()
        let events = ValueRecorder<String>()
        let secondCompleted = expectation(description: "second completed")
        let engine = TypingEngine { nanoseconds in
            await sleeper.sleep(nanoseconds: nanoseconds)
        }
        let first = try AutoTypeConfiguration(sourceText: "OLD", startDelaySeconds: 1)
        let second = try AutoTypeConfiguration(sourceText: "N")

        engine.start(
            configuration: first,
            onBeginTyping: { await events.append("old-begin") },
            onCharacter: { await events.append("old-\($0)") },
            onComplete: { await events.append("old-complete") },
            onError: { _ in await events.append("old-error") }
        )
        await sleeper.waitForCount(1)

        engine.start(
            configuration: second,
            onBeginTyping: { await events.append("new-begin") },
            onCharacter: { await events.append("new-\($0)") },
            onComplete: {
                await events.append("new-complete")
                secondCompleted.fulfill()
            },
            onError: { _ in await events.append("new-error") }
        )

        await fulfillment(of: [secondCompleted], timeout: 1)
        await sleeper.releaseAll()
        await Task.yield()
        let recordedEvents = await events.values
        XCTAssertEqual(recordedEvents, ["new-begin", "new-N", "new-complete"])
    }

    func testCharacterFailureCallsErrorOnceWithoutCompletion() async throws {
        let events = ValueRecorder<String>()
        let failed = expectation(description: "failed")
        let configuration = try AutoTypeConfiguration(sourceText: "A")
        let engine = TypingEngine { _ in }

        engine.start(
            configuration: configuration,
            onBeginTyping: { await events.append("begin") },
            onCharacter: { _ in throw TestError.injection },
            onComplete: { await events.append("complete") },
            onError: { _ in
                await events.append("error")
                failed.fulfill()
            }
        )

        await fulfillment(of: [failed], timeout: 1)
        let recordedEvents = await events.values
        XCTAssertEqual(recordedEvents, ["begin", "error"])
    }
}

private enum TestError: Error {
    case injection
}

private actor ValueRecorder<Value: Sendable> {
    private(set) var values: [Value] = []

    func append(_ value: Value) {
        values.append(value)
    }
}

private actor CancellationIgnoringSleeper {
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func sleep(nanoseconds: UInt64) async {
        await withCheckedContinuation { continuation in
            continuations.append(continuation)
        }
    }

    func releaseAll() {
        let pending = continuations
        continuations.removeAll()
        for continuation in pending {
            continuation.resume()
        }
    }

    func waitForCount(_ count: Int) async {
        for _ in 0..<1_000 {
            if continuations.count == count { return }
            await Task.yield()
        }
        XCTFail("Expected \(count) pending sleeps, got \(continuations.count)")
    }
}

private actor ManualSleeper {
    private struct Waiter {
        let id: UUID
        let nanoseconds: UInt64
        let continuation: CheckedContinuation<Void, Error>
    }

    private var waiters: [Waiter] = []

    var pendingNanoseconds: [UInt64] {
        waiters.map(\.nanoseconds)
    }

    func sleep(nanoseconds: UInt64) async throws {
        try Task.checkCancellation()
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiters.append(Waiter(id: id, nanoseconds: nanoseconds, continuation: continuation))
            }
        } onCancel: {
            Task { await self.cancel(id: id) }
        }
    }

    func releaseFirst() {
        guard !waiters.isEmpty else { return }
        waiters.removeFirst().continuation.resume()
    }

    func waitForCount(_ count: Int) async {
        for _ in 0..<1_000 {
            if waiters.count == count { return }
            await Task.yield()
        }
        XCTFail("Expected \(count) pending sleeps, got \(waiters.count)")
    }

    private func cancel(id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }
}
