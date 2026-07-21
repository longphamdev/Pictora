import AppKit
import SwiftUI

struct ShortcutRecorderView: NSViewRepresentable {
    @Binding var shortcut: KeyboardShortcut
    var minimumModifierCount = 2
    let onShortcutChange: (KeyboardShortcut) -> Bool

    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let button = ShortcutRecorderButton()
        button.minimumModifierCount = minimumModifierCount
        button.onShortcutChange = { newShortcut in
            guard onShortcutChange(newShortcut) else { return false }
            shortcut = newShortcut
            return true
        }
        button.shortcut = shortcut
        return button
    }

    func updateNSView(_ nsView: ShortcutRecorderButton, context: Context) {
        nsView.minimumModifierCount = minimumModifierCount
        nsView.shortcut = shortcut
    }
}

final class ShortcutRecorderButton: NSButton {
    var onShortcutChange: ((KeyboardShortcut) -> Bool)?
    var minimumModifierCount = 2
    var shortcut: KeyboardShortcut = KeyboardShortcut.default {
        didSet {
            title = shortcut.displayString
        }
    }

    private var isRecording = false {
        didSet {
            title = isRecording ? "Type shortcut…" : shortcut.displayString
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(beginRecording)
        title = shortcut.displayString
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    @objc private func beginRecording() {
        isRecording = true
        window?.makeFirstResponder(self)
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }

        let filteredModifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let modifierCount = [
            filteredModifiers.contains(.command),
            filteredModifiers.contains(.shift),
            filteredModifiers.contains(.option),
            filteredModifiers.contains(.control)
        ].filter { $0 }.count

        guard modifierCount >= minimumModifierCount else {
            NSSound.beep()
            return
        }

        let newShortcut = KeyboardShortcut(keyCode: event.keyCode, modifierFlagsRawValue: filteredModifiers.rawValue)
        guard onShortcutChange?(newShortcut) ?? true else {
            NSSound.beep()
            isRecording = false
            return
        }
        shortcut = newShortcut
        isRecording = false
    }
}
