import XCTest
@testable import Pictora

private final class NilThumbnailGenerator: ThumbnailGenerating {
    func thumbnailData(for image: NSImage, size: CGSize) -> Data? {
        return nil
    }
}

private struct FailingImageWriteFileSystem: CaptureFileSystem {
    let base = POSIXCaptureFileSystem()
    let failure: LocalStorageError

    func createExclusive(at url: URL) throws -> Int32 {
        try base.createExclusive(at: url)
    }

    func write(_ data: Data, to fd: Int32) throws {
        throw failure
    }

    func close(_ fd: Int32) {
        base.close(fd)
    }

    func remove(at url: URL) {
        base.remove(at: url)
    }
}

final class LocalStorageServiceTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalStorageServiceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func testImage(color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 40, height: 30))
        image.lockFocus()
        color.setFill()
        NSRect(x: 0, y: 0, width: 40, height: 30).fill()
        image.unlockFocus()
        return image
    }

    private func storedFiles() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    }

    func testSequentialSavesWithSameTimestampKeepSeparatePairs() async throws {
        let fixedDate = Date(timeIntervalSince1970: 1_767_323_045)
        let service = LocalStorageService(now: { fixedDate })
        let firstImage = testImage(color: .red)
        let secondImage = testImage(color: .blue)

        let first = try await service.save(image: firstImage, directoryPath: directory.path)
        let second = try await service.save(image: secondImage, directoryPath: directory.path)
        let firstThumbnail = try XCTUnwrap(first.thumbnailURL)
        let secondThumbnail = try XCTUnwrap(second.thumbnailURL)

        XCTAssertNotEqual(first.url, second.url)
        XCTAssertNotEqual(firstThumbnail, secondThumbnail)

        let firstImageData = try Data(contentsOf: first.url)
        let secondImageData = try Data(contentsOf: second.url)
        XCTAssertNotEqual(firstImageData, secondImageData)

        let files = try storedFiles()
        XCTAssertEqual(files.count, 4)
        for (imageURL, thumbnailURL) in [(first.url, firstThumbnail), (second.url, secondThumbnail)] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: imageURL.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: thumbnailURL.path))
            let imageStem = imageURL.deletingPathExtension().lastPathComponent
            let thumbStem = thumbnailURL.deletingPathExtension().lastPathComponent
            XCTAssertTrue(imageStem.hasPrefix("capture-"))
            XCTAssertTrue(thumbStem.hasPrefix("thumb-"))
            XCTAssertEqual(imageStem, "capture-" + thumbStem.dropFirst("thumb-".count))
            XCTAssertEqual(imageURL.pathExtension, "png")
            XCTAssertEqual(thumbnailURL.pathExtension, "jpg")
        }
    }

    func testConcurrentSavesWithSameTimestampKeepSeparatePairs() async throws {
        let fixedDate = Date(timeIntervalSince1970: 1_767_323_045)
        let service = LocalStorageService(now: { fixedDate })
        let count = 8
        let images = (0..<count).map { index in
            NSColor(calibratedRed: CGFloat(index) / CGFloat(count), green: 0.2, blue: 0.4, alpha: 1)
        }.map { testImage(color: $0) }
        let directoryPath = directory.path

        let results = try await withThrowingTaskGroup(of: (url: URL, thumbnailURL: URL?).self) { group in
            for image in images {
                group.addTask {
                    try await service.save(image: image, directoryPath: directoryPath)
                }
            }
            var collected: [(url: URL, thumbnailURL: URL?)] = []
            for try await result in group {
                collected.append(result)
            }
            return collected
        }

        XCTAssertEqual(results.count, count)
        XCTAssertEqual(Set(results.map(\.url.path)).count, count)
        let thumbnailPaths = try results.map { try XCTUnwrap($0.thumbnailURL).path }
        XCTAssertEqual(Set(thumbnailPaths).count, count)
        XCTAssertEqual(try storedFiles().count, count * 2)
        for result in results {
            XCTAssertTrue(FileManager.default.fileExists(atPath: result.url.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(result.thumbnailURL).path))
        }
    }

    func testExistingFilesAreLeftIntact() async throws {
        let fixedDate = Date(timeIntervalSince1970: 1_767_323_045)
        let service = LocalStorageService(now: { fixedDate })
        let existingImage = directory.appendingPathComponent("capture-2026-01-02T03-04-05Z.png")
        let existingThumbnail = directory.appendingPathComponent("thumb-2026-01-02T03-04-05Z.jpg")
        let imageBytes = Data("existing image".utf8)
        let thumbnailBytes = Data("existing thumbnail".utf8)
        try imageBytes.write(to: existingImage)
        try thumbnailBytes.write(to: existingThumbnail)

        let result = try await service.save(image: testImage(color: .green), directoryPath: directory.path)
        let thumbnailURL = try XCTUnwrap(result.thumbnailURL)

        XCTAssertNotEqual(result.url, existingImage)
        XCTAssertNotEqual(thumbnailURL, existingThumbnail)
        XCTAssertEqual(try Data(contentsOf: existingImage), imageBytes)
        XCTAssertEqual(try Data(contentsOf: existingThumbnail), thumbnailBytes)
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: thumbnailURL.path))
        XCTAssertEqual(try storedFiles().count, 4)
    }

    func testNilThumbnailWithFailedImageWriteLeavesExistingThumbnailIntact() async throws {
        let fixedDate = Date(timeIntervalSince1970: 1_767_323_045)
        let files = FailingImageWriteFileSystem(failure: .writeFailed(ENOSPC))
        let service = LocalStorageService(
            now: { fixedDate },
            thumbnailGenerator: NilThumbnailGenerator(),
            fileSystem: files
        )
        let unrelatedThumbnail = directory.appendingPathComponent("thumb-2026-01-02T03-04-05Z.jpg")
        let thumbnailBytes = Data("unrelated thumbnail".utf8)
        try thumbnailBytes.write(to: unrelatedThumbnail)

        do {
            _ = try await service.save(image: testImage(color: .orange), directoryPath: directory.path)
            XCTFail("Expected save to fail when the image write fails")
        } catch {
            XCTAssertNotNil(error as? LocalStorageError)
        }

        XCTAssertEqual(try Data(contentsOf: unrelatedThumbnail), thumbnailBytes)
        XCTAssertEqual(try storedFiles(), [unrelatedThumbnail.lastPathComponent])
    }

    func testNilThumbnailWithSuccessfulWriteReturnsNilAndLeavesExistingThumbnailIntact() async throws {
        let fixedDate = Date(timeIntervalSince1970: 1_767_323_045)
        let service = LocalStorageService(
            now: { fixedDate },
            thumbnailGenerator: NilThumbnailGenerator()
        )
        let unrelatedThumbnail = directory.appendingPathComponent("thumb-2026-01-02T03-04-05Z.jpg")
        let thumbnailBytes = Data("unrelated thumbnail".utf8)
        try thumbnailBytes.write(to: unrelatedThumbnail)

        let result = try await service.save(image: testImage(color: .purple), directoryPath: directory.path)

        XCTAssertNil(result.thumbnailURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.url.path))
        XCTAssertEqual(try Data(contentsOf: unrelatedThumbnail), thumbnailBytes)
        XCTAssertEqual(
            try storedFiles(),
            [unrelatedThumbnail.lastPathComponent, result.url.lastPathComponent].sorted()
        )
    }
}
