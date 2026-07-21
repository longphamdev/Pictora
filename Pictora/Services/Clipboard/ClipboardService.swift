import AppKit

final class ClipboardService {
    func readPlainText() -> String? {
        NSPasteboard.general.string(forType: .string)
    }

    func clear() {
        NSPasteboard.general.clearContents()
    }

    func copy(text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    func copy(image: NSImage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    @MainActor
    func copy(cgImage: CGImage) {
        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        copy(image: nsImage)
    }
}
