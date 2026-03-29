import AppKit
import Foundation

final class ScreenCaptureService {
    func captureImage() async throws -> NSImage {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("png")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", tempURL.path]

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0,
              let image = NSImage(contentsOf: tempURL) else {
            throw ScreenCaptureError.captureFailed
        }

        try? FileManager.default.removeItem(at: tempURL)
        return image
    }
}

enum ScreenCaptureError: Error {
    case captureFailed
}
