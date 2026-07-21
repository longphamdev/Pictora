import AppKit
import SwiftUI

struct AnnotationTextEditor: NSViewRepresentable {
    @Binding var text: String
    let fontSize: CGFloat
    let textColor: NSColor
    let onCommit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSTextView {
        let textView = TextView(frame: .zero)
        textView.coordinator = context.coordinator
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = false
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.allowsUndo = true
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.textColor = textColor
        textView.string = text
        textView.delegate = context.coordinator
        return textView
    }

    func updateNSView(_ nsView: NSTextView, context: Context) {
        context.coordinator.parent = self
        if nsView.string != text {
            let selected = nsView.selectedRanges
            nsView.string = text
            nsView.selectedRanges = selected
        }
        nsView.font = NSFont.systemFont(ofSize: fontSize)
        nsView.textColor = textColor
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: AnnotationTextEditor

        init(parent: AnnotationTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }
    }

    final class TextView: NSTextView {
        weak var coordinator: Coordinator?
        private var didRequestInitialFocus = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, !didRequestInitialFocus else { return }
            didRequestInitialFocus = true
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(self)
            }
        }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 {
                coordinator?.parent.onCancel()
                return
            }
            if event.keyCode == 36, event.modifierFlags.contains(.command) {
                coordinator?.parent.onCommit()
                return
            }
            super.keyDown(with: event)
        }
    }
}
