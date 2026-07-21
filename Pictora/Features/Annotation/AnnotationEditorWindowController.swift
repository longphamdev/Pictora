import AppKit
import SwiftUI

final class AnnotationEditorWindowController: NSWindowController, NSWindowDelegate {
    private let viewModel: AnnotationEditorViewModel
    private let onClose: (Bool, URL?) -> Void
    private var pendingResult: (Bool, URL?)?
    private var didDeliverResult = false

    init(viewModel: AnnotationEditorViewModel, onClose: @escaping (Bool, URL?) -> Void) {
        self.viewModel = viewModel
        self.onClose = onClose

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Annotation Editor – \(viewModel.record.createdAt.formatted(date: .numeric, time: .shortened))"
        window.minSize = NSSize(width: 800, height: 560)

        super.init(window: window)

        window.delegate = self
        window.contentView = NSHostingView(
            rootView: AnnotationEditorView(viewModel: viewModel) { [weak self] path in
                self?.finishExport(path)
            }
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bringForward() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        viewModel.resolveTextDraft()
        if pendingResult != nil || !viewModel.isDirty {
            return true
        }

        let alert = NSAlert()
        alert.messageText = "Discard changes?"
        alert.informativeText = "You have unsaved changes. Do you want to discard them?"
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        return alert.runModal() == .alertFirstButtonReturn
    }

    func windowWillClose(_ notification: Notification) {
        deliverResultIfNeeded(pendingResult ?? (false, nil))
    }

    private func finishExport(_ path: URL) {
        pendingResult = (true, path)
        window?.performClose(nil)
    }

    private func deliverResultIfNeeded(_ result: (Bool, URL?)) {
        guard !didDeliverResult else { return }
        didDeliverResult = true
        onClose(result.0, result.1)
    }
}
