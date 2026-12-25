import AppKit
import Darwin
import Foundation

final class LocalStorageService {
    private let fileManager = FileManager.default
    private let imageProcessingService = ImageProcessingService()
    private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    func save(image: NSImage, directoryPath: String = "") async throws -> (url: URL, thumbnailURL: URL) {
        return try await Task.detached(priority: .userInitiated) {
            let directory = try self.capturesDirectory(directoryPath: directoryPath)
            let timestamp = self.timestamp()

            guard let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let pngData = bitmap.representation(using: .png, properties: [:]) else {
                throw LocalStorageError.encodingFailed
            }
            let thumbnailData = self.imageProcessingService.thumbnailData(for: image)

            var attempt = 0
            while true {
                let stem = attempt == 0 ? timestamp : "\(timestamp)-\(attempt + 1)"
                let url = directory.appendingPathComponent("capture-\(stem).png")
                let thumbnailURL = directory.appendingPathComponent("thumb-\(stem).jpg")

                let imageFD = self.openExclusive(url)
                guard imageFD >= 0 else {
                    if errno == EEXIST {
                        attempt += 1
                        continue
                    }
                    throw LocalStorageError.writeFailed(errno)
                }

                let thumbnailFD: Int32
                if thumbnailData != nil {
                    thumbnailFD = self.openExclusive(thumbnailURL)
                    if thumbnailFD < 0 {
                        let error = errno
                        close(imageFD)
                        unlink(url.path)
                        if error == EEXIST {
                            attempt += 1
                            continue
                        }
                        throw LocalStorageError.writeFailed(error)
                    }
                } else {
                    thumbnailFD = -1
                }

                var imageOpen = true
                var thumbnailOpen = thumbnailFD >= 0
                do {
                    try self.writeAll(pngData, to: imageFD)
                    close(imageFD)
                    imageOpen = false
                    if let thumbnailData, thumbnailFD >= 0 {
                        try self.writeAll(thumbnailData, to: thumbnailFD)
                        close(thumbnailFD)
                        thumbnailOpen = false
                    }
                } catch {
                    if imageOpen { close(imageFD) }
                    if thumbnailOpen { close(thumbnailFD) }
                    unlink(url.path)
                    unlink(thumbnailURL.path)
                    throw error
                }

                return (url, thumbnailURL)
            }
        }.value
    }

    private func openExclusive(_ url: URL) -> Int32 {
        return Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
    }

    private func writeAll(_ data: Data, to fd: Int32) throws {
        try data.withUnsafeBytes { rawBuffer in
            var offset = 0
            while offset < rawBuffer.count {
                let written = Darwin.write(fd, rawBuffer.baseAddress!.advanced(by: offset), rawBuffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw LocalStorageError.writeFailed(errno)
                }
                offset += written
            }
        }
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

    private func timestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        return formatter.string(from: now()).replacingOccurrences(of: ":", with: "-")
    }
}

enum LocalStorageError: Error {
    case encodingFailed
    case writeFailed(Int32)
}
