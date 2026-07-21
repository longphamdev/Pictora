import CoreGraphics
import Foundation

protocol TextInjecting: AnyObject {
    func type(character: Character) throws
}

enum TextInjectionError: LocalizedError, Equatable {
    case eventSourceUnavailable
    case keyEventCreationFailed

    var errorDescription: String? {
        switch self {
        case .eventSourceUnavailable:
            return "Unable to access the keyboard event source."
        case .keyEventCreationFailed:
            return "Unable to create keyboard events."
        }
    }
}

final class UnavailableTextInjector: TextInjecting {
    func type(character: Character) throws {
        throw TextInjectionError.eventSourceUnavailable
    }
}

final class CGEventTextInjector: TextInjecting {
    private let source: CGEventSource

    init() throws {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            throw TextInjectionError.eventSourceUnavailable
        }
        self.source = source
    }

    func type(character: Character) throws {
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
            throw TextInjectionError.keyEventCreationFailed
        }

        var buffer = Self.utf16Buffer(for: character)
        buffer.withUnsafeMutableBufferPointer { pointer in
            guard let baseAddress = pointer.baseAddress else { return }
            keyDown.keyboardSetUnicodeString(
                stringLength: pointer.count,
                unicodeString: baseAddress
            )
            keyUp.keyboardSetUnicodeString(
                stringLength: pointer.count,
                unicodeString: baseAddress
            )
        }

        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    static func utf16Buffer(for character: Character) -> [UniChar] {
        Array(String(character).utf16)
    }
}
