import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

final class AnnotationExportService {
    private let clipboardService: ClipboardService
    private let fileManager = FileManager.default

    init(clipboardService: ClipboardService) {
        self.clipboardService = clipboardService
    }

    func saveAndCopy(
        source: CGImage,
        document: AnnotationDocument,
        beside sourceURL: URL
    ) async throws -> URL {
        let result = try await Task.detached(priority: .userInitiated) {
            let renderer = AnnotationRenderer()
            let rendered = try renderer.render(source: source, document: document)

            let destination = try self.availableURL(beside: sourceURL)
            let data = try self.pngData(from: rendered)

            try data.write(to: destination, options: .atomic)

            return (destination, rendered)
        }.value

        await clipboardService.copy(cgImage: result.1)
        return result.0
    }

    private func availableURL(beside sourceURL: URL) throws -> URL {
        let directory = sourceURL.deletingLastPathComponent()
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        let ext = sourceURL.pathExtension

        let base = directory.appendingPathComponent("\(stem)-annotated").appendingPathExtension(ext)
        if !fileManager.fileExists(atPath: base.path) {
            return base
        }

        for i in 2... {
            let candidate = directory.appendingPathComponent("\(stem)-annotated-\(i)").appendingPathExtension(ext)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }

        throw AnnotationExportError.noAvailableFilename
    }

    private func pngData(from cgImage: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            throw AnnotationExportError.encodingFailed
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw AnnotationExportError.encodingFailed
        }
        return data as Data
    }
}

enum AnnotationExportError: Error, LocalizedError {
    case encodingFailed
    case noAvailableFilename

    var errorDescription: String? {
        switch self {
        case .encodingFailed: return "Failed to encode the edited image as PNG."
        case .noAvailableFilename: return "No available filename for the annotated image."
        }
    }
}
