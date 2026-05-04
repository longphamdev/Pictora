import AppKit
import Foundation

final class LocalStorageService {
    private let fileManager = FileManager.default
    private let imageProcessingService = ImageProcessingService()

    func save(image: NSImage, directoryPath: String = "") async throws -> (url: URL, thumbnailURL: URL) {
        return try await Task.detached(priority: .userInitiated) {
            let directory = try self.capturesDirectory(directoryPath: directoryPath)
            let url = directory.appendingPathComponent(self.filename())

            guard let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let pngData = bitmap.representation(using: .png, properties: [:]) else {
                throw LocalStorageError.encodingFailed
            }
            try pngData.write(to: url)

            let thumbnailFilename = self.thumbnailFilename()
            let thumbnailURL = directory.appendingPathComponent(thumbnailFilename)
            if let thumbnailData = self.imageProcessingService.thumbnailData(for: image) {
                try thumbnailData.write(to: thumbnailURL)
            }

            return (url, thumbnailURL)
        }.value
    }

    private func capturesDirectory(directoryPath: String) throws -> URL {
        let trimmedPath = directoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let directory: URL

        if trimmedPath.isEmpty {
            let base = fileManager.urls(for: .picturesDirectory, in: .userDomainMask).first ?? fileManager.homeDirectoryForCurrentUser
            directory = base.appendingPathComponent("Pictora", isDirectory: true)
        } else {
            directory = URL(fileURLWithPath: NSString(string: trimmedPath).expandingTildeInPath, isDirectory: true)
        }

        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    private func filename() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        return "capture-\(formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-" )).png"
    }

    private func thumbnailFilename() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        return "thumb-\(formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-" )).jpg"
    }
}

enum LocalStorageError: Error {
    case encodingFailed
}