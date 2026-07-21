import Foundation

struct AutoTypeConfiguration: Equatable {
    static let cpmRange = 1...2000
    static let delayRange = 0.0...60.0
    static let defaultCPM = 300
    static let defaultDelay: TimeInterval = 0

    let sourceText: String
    let cpm: Int
    let startDelaySeconds: TimeInterval

    init(
        sourceText: String,
        cpm: Int = AutoTypeConfiguration.defaultCPM,
        startDelaySeconds: TimeInterval = AutoTypeConfiguration.defaultDelay
    ) throws {
        guard !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AutoTypeValidationError.emptyClipboard
        }
        guard Self.cpmRange.contains(cpm) else {
            throw AutoTypeValidationError.cpmOutOfRange
        }
        guard Self.delayRange.contains(startDelaySeconds) else {
            throw AutoTypeValidationError.delayOutOfRange
        }

        self.sourceText = sourceText
        self.cpm = cpm
        self.startDelaySeconds = startDelaySeconds
    }

    var characterCount: Int {
        sourceText.count
    }
}

enum AutoTypeValidationError: LocalizedError, Equatable {
    case emptyClipboard
    case cpmOutOfRange
    case delayOutOfRange

    var errorDescription: String? {
        switch self {
        case .emptyClipboard:
            return "Clipboard does not contain non-whitespace plain text."
        case .cpmOutOfRange:
            return "Typing speed must be between 1 and 2000 CPM."
        case .delayOutOfRange:
            return "Delay must be between 0 and 60 seconds."
        }
    }
}

enum AutoTypeRunState: Equatable {
    case idle
    case waiting
    case typing
    case stopped
    case completed
    case failed(String)

    var isActive: Bool {
        switch self {
        case .waiting, .typing:
            return true
        case .idle, .stopped, .completed, .failed:
            return false
        }
    }

    var statusText: String {
        switch self {
        case .idle:
            return "Ready"
        case .waiting:
            return "Waiting to type"
        case .typing:
            return "Typing"
        case .stopped:
            return "Typing stopped"
        case .completed:
            return "Typing complete"
        case .failed(let message):
            return message
        }
    }
}

struct AutoTypeProgress: Equatable {
    static let zero = AutoTypeProgress(emittedCharacterCount: 0, totalCharacterCount: 0)

    let emittedCharacterCount: Int
    let totalCharacterCount: Int

    var fractionCompleted: Double {
        guard totalCharacterCount > 0 else { return 0 }
        return min(1, Double(emittedCharacterCount) / Double(totalCharacterCount))
    }

    var isComplete: Bool {
        totalCharacterCount > 0 && emittedCharacterCount == totalCharacterCount
    }
}

enum AutoTypeClipboardPreview: Equatable {
    case empty
    case text(String)

    var text: String? {
        if case .text(let text) = self {
            return text
        }
        return nil
    }
}
