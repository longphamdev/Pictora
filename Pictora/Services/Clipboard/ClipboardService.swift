import AppKit

final class ClipboardService {
    private let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    func readPlainText() -> String? {
        pasteboard.string(forType: .string)
    }

    func clear() {
        pasteboard.clearContents()
    }

    func copy(text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    func copy(image: NSImage) {
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    @MainActor
    func copy(cgImage: CGImage) {
        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        copy(image: nsImage)
    }
}
