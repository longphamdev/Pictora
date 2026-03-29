import AppKit
import SwiftUI

struct ShortcutRecorderView: NSViewRepresentable {
    @Binding var shortcut: KeyboardShortcut
    let onShortcutChange: () -> Void

    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let button = ShortcutRecorderButton()
        button.onShortcutChange = { newShortcut in
            shortcut = newShortcut
            onShortcutChange()
        }
        button.shortcut = shortcut
        return button
    }

    func updateNSView(_ nsView: ShortcutRecorderButton, context: Context) {
        nsView.shortcut = shortcut
    }
}

final class ShortcutRecorderButton: NSButton {
    var onShortcutChange: ((KeyboardShortcut) -> Void)?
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

        guard modifierCount >= 2 else {
            NSSound.beep()
            return
        }

        let newShortcut = KeyboardShortcut(keyCode: event.keyCode, modifierFlagsRawValue: filteredModifiers.rawValue)
        shortcut = newShortcut
        isRecording = false
        onShortcutChange?(newShortcut)
    }
}
