import AppKit
import XCTest
@testable import Pictora

@MainActor
final class GlobalHotKeyManagerTests: XCTestCase {
    func testDistinctShortcutsPassValidation() throws {
        try GlobalHotKeyManager.validateNoDuplicateShortcuts([
            1: .captureRegion,
            2: .captureFullScreen,
            3: .toggleAutoType
        ])
    }

    func testDuplicateShortcutThrowsDuplicateError() {
        XCTAssertThrowsError(
            try GlobalHotKeyManager.validateNoDuplicateShortcuts([
                1: .captureRegion,
                2: .captureRegion
            ])
        ) { error in
            XCTAssertEqual(error as? GlobalHotKeyRegistrationError, .duplicate(.captureRegion))
        }
    }

    func testRollbackErrorDescribesBothFailures() {
        let original = GlobalHotKeyRegistrationError.registrationFailed(id: 1, status: -1)
        let rollback = GlobalHotKeyRegistrationError.registrationFailed(id: 2, status: -2)
        let error = GlobalHotKeyRegistrationError.rollbackFailed(original: original, rollback: rollback)

        XCTAssertEqual(
            error.localizedDescription,
            "Shortcut registration failed (macOS could not register the shortcut (Carbon error -1).), and the previous shortcuts could not be restored (macOS could not register the shortcut (Carbon error -2).)."
        )
    }

    func testSameKeyWithDifferentModifiersIsNotDuplicate() throws {
        let commandShortcut = KeyboardShortcut(
            keyCode: 1,
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue
        )
        let controlShortcut = KeyboardShortcut(
            keyCode: 1,
            modifierFlagsRawValue: NSEvent.ModifierFlags.control.rawValue
        )

        try GlobalHotKeyManager.validateNoDuplicateShortcuts([
            1: commandShortcut,
            2: controlShortcut
        ])
    }
}
