import AppKit
import Foundation

enum CaptureKind {
    case regionInteractive
    case fullScreen
}

protocol ScreenCapturing {
    func captureImage(kind: CaptureKind) async throws -> NSImage
}

final class ScreenCaptureService: ScreenCapturing {
    func captureImage(kind: CaptureKind) async throws -> NSImage {
        return try await Task.detached(priority: .userInitiated) {
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("png")

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            switch kind {
            case .regionInteractive:
                process.arguments = ["-i", tempURL.path]
            case .fullScreen:
                process.arguments = [tempURL.path]
            }

            try process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0,
                  let image = NSImage(contentsOf: tempURL) else {
                throw ScreenCaptureError.captureFailed
            }

            try? FileManager.default.removeItem(at: tempURL)
            return image
        }.value
    }
}

enum ScreenCaptureError: Error {
    case captureFailed
}