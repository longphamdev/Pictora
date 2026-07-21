import AppKit
import Carbon
import Foundation

struct KeyboardShortcut: Codable, Equatable, Hashable {
    let keyCode: UInt16
    let modifierFlagsRawValue: UInt

    static let `default` = captureRegion

    static let captureRegion = KeyboardShortcut(
        keyCode: UInt16(kVK_ANSI_1),
        modifierFlagsRawValue: NSEvent.ModifierFlags([.command, .shift]).rawValue
    )

    static let captureFullScreen = KeyboardShortcut(
        keyCode: UInt16(kVK_ANSI_2),
        modifierFlagsRawValue: NSEvent.ModifierFlags([.command, .shift]).rawValue
    )

    static let toggleClipboardMode = KeyboardShortcut(
        keyCode: UInt16(kVK_ANSI_A),
        modifierFlagsRawValue: NSEvent.ModifierFlags([.command, .shift]).rawValue
    )

    static let toggleAIAnswerMode = KeyboardShortcut(
        keyCode: UInt16(kVK_ANSI_Grave),
        modifierFlagsRawValue: NSEvent.ModifierFlags([.command, .shift]).rawValue
    )

    static let toggleAutoType = KeyboardShortcut(
        keyCode: UInt16(kVK_ANSI_S),
        modifierFlagsRawValue: NSEvent.ModifierFlags.control.rawValue
    )

    var modifiers: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifierFlagsRawValue)
    }

    var carbonModifiers: UInt32 {
        var result: UInt32 = 0
        if modifiers.contains(.command) { result |= UInt32(cmdKey) }
        if modifiers.contains(.shift) { result |= UInt32(shiftKey) }
        if modifiers.contains(.option) { result |= UInt32(optionKey) }
        if modifiers.contains(.control) { result |= UInt32(controlKey) }
        return result
    }

    var displayString: String {
        let modifierString = [
            modifiers.contains(.command) ? "⌘" : nil,
            modifiers.contains(.shift) ? "⇧" : nil,
            modifiers.contains(.option) ? "⌥" : nil,
            modifiers.contains(.control) ? "⌃" : nil
        ]
        .compactMap { $0 }
        .joined()

        return modifierString + keyDisplay
    }

    private var keyDisplay: String {
        switch Int(keyCode) {
        case kVK_ANSI_A:
            return "A"
        case kVK_ANSI_B:
            return "B"
        case kVK_ANSI_C:
            return "C"
        case kVK_ANSI_D:
            return "D"
        case kVK_ANSI_E:
            return "E"
        case kVK_ANSI_F:
            return "F"
        case kVK_ANSI_G:
            return "G"
        case kVK_ANSI_H:
            return "H"
        case kVK_ANSI_I:
            return "I"
        case kVK_ANSI_J:
            return "J"
        case kVK_ANSI_K:
            return "K"
        case kVK_ANSI_L:
            return "L"
        case kVK_ANSI_M:
            return "M"
        case kVK_ANSI_N:
            return "N"
        case kVK_ANSI_O:
            return "O"
        case kVK_ANSI_P:
            return "P"
        case kVK_ANSI_Q:
            return "Q"
        case kVK_ANSI_R:
            return "R"
        case kVK_ANSI_S:
            return "S"
        case kVK_ANSI_T:
            return "T"
        case kVK_ANSI_U:
            return "U"
        case kVK_ANSI_V:
            return "V"
        case kVK_ANSI_W:
            return "W"
        case kVK_ANSI_X:
            return "X"
        case kVK_ANSI_Y:
            return "Y"
        case kVK_ANSI_Z:
            return "Z"
        case kVK_ANSI_0:
            return "0"
        case kVK_ANSI_1:
            return "1"
        case kVK_ANSI_2:
            return "2"
        case kVK_ANSI_3:
            return "3"
        case kVK_ANSI_4:
            return "4"
        case kVK_ANSI_5:
            return "5"
        case kVK_ANSI_6:
            return "6"
        case kVK_ANSI_7:
            return "7"
        case kVK_ANSI_8:
            return "8"
        case kVK_ANSI_9:
            return "9"
        case kVK_ANSI_Grave:
            return "`"
        default:
            return "Key \(keyCode)"
        }
    }
}
