import AppKit
import Darwin
import Foundation

protocol ThumbnailGenerating {
    func thumbnailData(for image: NSImage, size: CGSize) -> Data?
}

extension ImageProcessingService: ThumbnailGenerating {}

protocol CaptureFileSystem {
    func createExclusive(at url: URL) throws -> Int32
    func write(_ data: Data, to fd: Int32) throws
    func close(_ fd: Int32)
    func remove(at url: URL)
}

struct POSIXCaptureFileSystem: CaptureFileSystem {
    func createExclusive(at url: URL) throws -> Int32 {
        let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
        if fd < 0 {
            let error = errno
            if error == EEXIST {
                throw LocalStorageError.fileExists
            }
            throw LocalStorageError.writeFailed(error)
        }
        return fd
    }

    func write(_ data: Data, to fd: Int32) throws {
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

    func close(_ fd: Int32) {
        Darwin.close(fd)
    }

    func remove(at url: URL) {
        unlink(url.path)
    }
}

final class LocalStorageService {
    private let fileManager = FileManager.default
    private let thumbnailGenerator: ThumbnailGenerating
    private let fileSystem: CaptureFileSystem
    private let now: () -> Date

    init(
        now: @escaping () -> Date = Date.init,
        thumbnailGenerator: ThumbnailGenerating = ImageProcessingService(),
        fileSystem: CaptureFileSystem = POSIXCaptureFileSystem()
    ) {
        self.now = now
        self.thumbnailGenerator = thumbnailGenerator
        self.fileSystem = fileSystem
    }

    func save(image: NSImage, directoryPath: String = "") async throws -> (url: URL, thumbnailURL: URL?) {
        return try await Task.detached(priority: .userInitiated) {
            let directory = try self.capturesDirectory(directoryPath: directoryPath)
            let timestamp = self.timestamp()

            guard let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let pngData = bitmap.representation(using: .png, properties: [:]) else {
                throw LocalStorageError.encodingFailed
            }
            let thumbnailData = self.thumbnailGenerator.thumbnailData(for: image, size: CGSize(width: 160, height: 120))

            var attempt = 0
            while true {
                let stem = attempt == 0 ? timestamp : "\(timestamp)-\(attempt + 1)"
                let url = directory.appendingPathComponent("capture-\(stem).png")
                let thumbnailURL = thumbnailData.map { _ in directory.appendingPathComponent("thumb-\(stem).jpg") }

                var imageFD: Int32?
                var thumbnailFD: Int32?
                var createdURLs: [URL] = []

                do {
                    imageFD = try self.fileSystem.createExclusive(at: url)
                    createdURLs.append(url)

                    if let thumbnailData, let thumbnailURL {
                        thumbnailFD = try self.fileSystem.createExclusive(at: thumbnailURL)
                        createdURLs.append(thumbnailURL)
                    }

                    try self.fileSystem.write(pngData, to: imageFD!)
                    self.fileSystem.close(imageFD!)
                    imageFD = nil

                    if let thumbnailData, let thumbnailURL, let fd = thumbnailFD {
                        try self.fileSystem.write(thumbnailData, to: fd)
                        self.fileSystem.close(fd)
                        thumbnailFD = nil
                    }
                } catch {
                    if let imageFD { self.fileSystem.close(imageFD) }
                    if let thumbnailFD { self.fileSystem.close(thumbnailFD) }
                    for createdURL in createdURLs {
                        self.fileSystem.remove(at: createdURL)
                    }
                    if case LocalStorageError.fileExists = error {
                        attempt += 1
                        continue
                    }
                    throw error
                }

                return (url, thumbnailData == nil ? nil : thumbnailURL)
            }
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

    private func timestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        return formatter.string(from: now()).replacingOccurrences(of: ":", with: "-")
    }
}

enum LocalStorageError: Error {
    case encodingFailed
    case fileExists
    case writeFailed(Int32)
}
