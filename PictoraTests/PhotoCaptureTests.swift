import AppKit
import Combine
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Pictora

private final class PhotoTestHomeFileManager: FileManager {
    let home: URL

    init(home: URL) {
        self.home = home
        super.init()
    }

    override var homeDirectoryForCurrentUser: URL {
        home
    }
}

private struct DeniedScreenRecordingPermission: ScreenRecordingPermissionProviding {
    func currentStatus() -> ScreenRecordingPermissionService.Status {
        .denied
    }

    func requestAccess() -> Bool { false }
    func openSystemSettings() {}
}

private struct GrantedScreenRecordingPermission: ScreenRecordingPermissionProviding {
    func currentStatus() -> ScreenRecordingPermissionService.Status {
        .granted
    }

    func requestAccess() -> Bool { true }
    func openSystemSettings() {}
}

private final class ControlledScreenCaptureService: ScreenCapturing, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<NSImage, Error>?
    private var startWaiter: CheckedContinuation<Void, Never>?
    private var started = false

    func captureImage(kind: CaptureKind) async throws -> NSImage {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            self.continuation = continuation
            started = true
            let waiter = startWaiter
            startWaiter = nil
            lock.unlock()
            waiter?.resume()
        }
    }

    func waitUntilStarted() async {
        await withCheckedContinuation { continuation in
            lock.lock()
            if started {
                lock.unlock()
                continuation.resume()
            } else {
                startWaiter = continuation
                lock.unlock()
            }
        }
    }

    func finish(with image: NSImage) {
        lock.lock()
        let continuation = continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: image)
    }
}

private final class SpyCaptureNotifications: CaptureNotificationSending {
    var savedPaths: [String] = []
    var uploadedFileNames: [String] = []
    var failedUploadFileNames: [String] = []

    func notifyCaptureSaved(localPath: String) {
        savedPaths.append(localPath)
    }

    func notifyUploadSuccess(fileName: String, remotePath: String) {
        uploadedFileNames.append(fileName)
    }

    func notifyUploadFailure(fileName: String, errorMessage: String) {
        failedUploadFileNames.append(fileName)
    }
}

private final class StubTextRecognitionService: TextRecognizing {
    var receivedPixelSize: (width: Int, height: Int)?
    var textToReturn = "Recognized text"

    func recognizeText(in image: NSImage) async throws -> String {
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            receivedPixelSize = (cgImage.width, cgImage.height)
        }
        return textToReturn
    }
}

private final class SpyCameraChooser: CameraChooserPresenting {
    var presentCount = 0

    func present() {
        presentCount += 1
    }
}

private final class CountingScreenCaptureService: ScreenCapturing, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var captureCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func captureImage(kind: CaptureKind) async throws -> NSImage {
        lock.lock()
        count += 1
        lock.unlock()
        return NSImage(size: NSSize(width: 1, height: 1))
    }
}

@MainActor
final class PhotoCaptureTests: XCTestCase {
    private var home: URL!
    private var capturesDirectory: URL!
    private var defaults: UserDefaults!
    private var defaultsSuiteName: String!
    private var preferences: AppPreferences!
    private var historyStore: CaptureHistoryStore!
    private var pasteboard: NSPasteboard!
    private var clipboardPasteboard: NSPasteboard!
    private var clipboardService: ClipboardService!
    private var notifications: SpyCaptureNotifications!
    private var ocrService: StubTextRecognitionService!
    private var coordinator: CaptureCoordinator!
    private var requestor: PhotoImportRequestor!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoCaptureTests-\(UUID().uuidString)", isDirectory: true)
        home = root.appendingPathComponent("home", isDirectory: true)
        capturesDirectory = root.appendingPathComponent("captures", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: capturesDirectory, withIntermediateDirectories: true)

        defaultsSuiteName = "PhotoCaptureTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuiteName)
        defaults.removePersistentDomain(forName: defaultsSuiteName)

        let configStore = AppConfigStore(
            fileManager: PhotoTestHomeFileManager(home: home),
            defaults: defaults
        )
        preferences = AppPreferences(configStore: configStore)
        preferences.localSaveDirectory = capturesDirectory.path
        preferences.clipboardMode = .image
        preferences.notificationsEnabled = true
        preferences.shouldUploadToCloud = false
        preferences.storeExtractedTextInHistory = true

        historyStore = CaptureHistoryStore()
        pasteboard = NSPasteboard(name: NSPasteboard.Name("PhotoCaptureTests-input-\(UUID().uuidString)"))
        pasteboard.clearContents()
        clipboardPasteboard = NSPasteboard(name: NSPasteboard.Name("PhotoCaptureTests-output-\(UUID().uuidString)"))
        clipboardPasteboard.clearContents()
        clipboardService = ClipboardService(pasteboard: clipboardPasteboard)
        notifications = SpyCaptureNotifications()
        ocrService = StubTextRecognitionService()
        coordinator = CaptureCoordinator(
            preferences: preferences,
            historyStore: historyStore,
            captureService: ScreenCaptureService(),
            storageService: LocalStorageService(),
            ocrService: ocrService,
            clipboardService: clipboardService,
            uploadService: RcloneUploadService(validator: RcloneConfigValidator()),
            notificationService: notifications,
            permissionService: DeniedScreenRecordingPermission()
        )
        requestor = PhotoImportRequestor(
            coordinator: coordinator,
            importService: PhotoImportService()
        )
    }

    override func tearDownWithError() throws {
        if let defaults, let defaultsSuiteName {
            defaults.removePersistentDomain(forName: defaultsSuiteName)
        }
        defaults = nil
        if let home {
            try? FileManager.default.removeItem(at: home.deletingLastPathComponent())
        }
        try super.tearDownWithError()
    }

    private func makeRawImage(width: Int = 40, height: Int = 30) -> CGImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return context.makeImage()!
    }

    private func makeImageData(type: UTType, orientation: UInt32? = nil) throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        var properties: [CFString: Any] = [:]
        if let orientation {
            properties[kCGImagePropertyOrientation] = orientation
        }
        CGImageDestinationAddImage(destination, makeRawImage(), properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func makeMultiImageHEICData() throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 2, nil)
        )
        CGImageDestinationAddImage(destination, makeRawImage(width: 40, height: 30), nil)
        CGImageDestinationAddImage(destination, makeRawImage(width: 70, height: 50), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func makeMultiPageTIFFData(pageCount: Int) throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(data, UTType.tiff.identifier as CFString, pageCount, nil)
        )
        for _ in 0..<pageCount {
            CGImageDestinationAddImage(destination, makeRawImage(), nil)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func makePDFData(pageCount: Int) throws -> Data {
        let data = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: data))
        var mediaBox = CGRect(x: 0, y: 0, width: 120, height: 90)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &mediaBox, nil))
        let image = makeRawImage()
        for _ in 0..<pageCount {
            context.beginPDFPage(nil)
            context.draw(image, in: mediaBox)
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    private func makeAppState(
        cameraChooser: CameraChooserPresenting,
        permissionService: ScreenRecordingPermissionProviding,
        captureService: ScreenCapturing
    ) -> AppState {
        let localCoordinator = CaptureCoordinator(
            preferences: preferences,
            historyStore: historyStore,
            captureService: captureService,
            storageService: LocalStorageService(),
            ocrService: ocrService,
            clipboardService: clipboardService,
            uploadService: RcloneUploadService(validator: RcloneConfigValidator()),
            notificationService: notifications,
            permissionService: permissionService
        )
        let annotationCoordinator = AnnotationCoordinator(
            historyStore: historyStore,
            exportService: AnnotationExportService(clipboardService: clipboardService)
        )
        return AppState(
            preferences: preferences,
            historyStore: historyStore,
            captureCoordinator: localCoordinator,
            annotationCoordinator: annotationCoordinator,
            autoTypeController: AutoTypeController(clipboardService: clipboardService),
            launchedAtLogin: false,
            permissionService: permissionService,
            cameraChooser: cameraChooser
        )
    }

    private func storedFiles() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: capturesDirectory.path).sorted()
    }

    private func pixelSize(of image: NSImage) throws -> (width: Int, height: Int) {
        let cgImage = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        return (cgImage.width, cgImage.height)
    }

    private func pixelColors(of image: NSImage) throws -> (top: (Int, Int, Int), bottom: (Int, Int, Int), width: Int, height: Int) {
        let cgImage = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let width = cgImage.width
        let height = cgImage.height
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        buffer.withUnsafeMutableBytes { raw in
            let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        func color(x: Int, y: Int) -> (Int, Int, Int) {
            let offset = y * bytesPerRow + x * 4
            return (Int(buffer[offset]), Int(buffer[offset + 1]), Int(buffer[offset + 2]))
        }
        return (color(x: width / 2, y: 5), color(x: width / 2, y: height - 5), width, height)
    }

    private func assertUprightPortrait(_ image: NSImage, file: StaticString = #filePath, line: UInt = #line) throws {
        let colors = try pixelColors(of: image)
        XCTAssertEqual(colors.width, 30, file: file, line: line)
        XCTAssertEqual(colors.height, 40, file: file, line: line)
        XCTAssertGreaterThan(colors.top.0, 180, "top should be red, got \(colors.top)", file: file, line: line)
        XCTAssertLessThan(colors.top.2, 100, "top should be red, got \(colors.top)", file: file, line: line)
        XCTAssertLessThan(colors.bottom.0, 100, "bottom should be blue, got \(colors.bottom)", file: file, line: line)
        XCTAssertGreaterThan(colors.bottom.2, 180, "bottom should be blue, got \(colors.bottom)", file: file, line: line)
    }

    private func selectAndWaitForRecord(
        from pasteboard: NSPasteboard,
        expectedCount: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let expectation = expectation(description: "capture record \(expectedCount)")
        var cancellable: AnyCancellable?
        cancellable = historyStore.$records
            .sink { records in
                if records.count >= expectedCount {
                    expectation.fulfill()
                }
            }

        let handled = requestor.readSelection(from: pasteboard)
        guard handled else {
            cancellable?.cancel()
            XCTFail("readSelection declined a supported image pasteboard", file: file, line: line)
            return
        }
        await fulfillment(of: [expectation], timeout: 5)
        cancellable?.cancel()
    }

    func testReadSelectionAcceptsImageOnPrivatePasteboardAndProcessesCapture() async throws {
        let imageData = try makeImageData(type: .png)
        XCTAssertTrue(pasteboard.setData(imageData, forType: .png))

        await selectAndWaitForRecord(from: pasteboard, expectedCount: 1)

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(historyStore.records.count, 1)
        XCTAssertEqual(record.uploadStatus, .skipped)
        XCTAssertEqual(record.captureMode, .camera)
        XCTAssertTrue(record.imagePath.hasPrefix(capturesDirectory.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.imagePath))
        let thumbnailPath = try XCTUnwrap(record.thumbnailPath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: thumbnailPath))
        XCTAssertEqual(notifications.savedPaths, [record.imagePath])
        XCTAssertEqual(try storedFiles().count, 2)
        XCTAssertTrue(clipboardPasteboard.canReadItem(withDataConformingToTypes: NSImage.imageTypes))
        XCTAssertNotNil(NSImage(pasteboard: clipboardPasteboard))
    }

    func testFileURLPhotoIsSecuredBeforeReadSelectionReturns() async throws {
        let sourceURL = home.deletingLastPathComponent().appendingPathComponent("incoming-photo.jpg")
        let imageData = try makeImageData(type: .jpeg)
        try imageData.write(to: sourceURL)
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.writeObjects([sourceURL as NSURL]))

        let expectation = expectation(description: "capture record added")
        var cancellable: AnyCancellable?
        cancellable = historyStore.$records
            .dropFirst()
            .sink { records in
                if records.count == 1 {
                    expectation.fulfill()
                }
            }

        XCTAssertTrue(requestor.readSelection(from: pasteboard))
        try FileManager.default.removeItem(at: sourceURL)
        await fulfillment(of: [expectation], timeout: 5)
        cancellable?.cancel()

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertNotEqual(record.imagePath, "Capture failed")
        XCTAssertEqual(record.uploadStatus, .skipped)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.imagePath))
        let savedImage = try XCTUnwrap(NSImage(contentsOfFile: record.imagePath))
        XCTAssertEqual(try pixelSize(of: savedImage).width, 40)
        XCTAssertEqual(try pixelSize(of: savedImage).height, 30)
    }

    func testPhotoIsHandledAsCameraCaptureRegardlessOfModeAtDelivery() async throws {
        preferences.clipboardMode = .ocrText
        let imageData = try makeImageData(type: .png)
        XCTAssertTrue(pasteboard.setData(imageData, forType: .png))

        await selectAndWaitForRecord(from: pasteboard, expectedCount: 1)

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(record.captureMode, .camera)
        XCTAssertNil(record.extractedText)
        XCTAssertNil(ocrService.receivedPixelSize)
        XCTAssertTrue(clipboardPasteboard.canReadItem(withDataConformingToTypes: NSImage.imageTypes))
        XCTAssertNil(clipboardPasteboard.string(forType: .string))

        let annotationCoordinator = AnnotationCoordinator(
            historyStore: historyStore,
            exportService: AnnotationExportService(clipboardService: clipboardService)
        )
        annotationCoordinator.refreshAvailability()
        guard case .ready = annotationCoordinator.availability else {
            return XCTFail("Expected the photo to be eligible for annotation regardless of delivery mode")
        }
    }

    func testPhotoImportWorksWithoutScreenRecordingPermission() async throws {
        let imageData = try makeImageData(type: .png)
        XCTAssertTrue(pasteboard.setData(imageData, forType: .png))

        await selectAndWaitForRecord(from: pasteboard, expectedCount: 1)

        XCTAssertEqual(historyStore.records.count, 1)
        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertNotEqual(record.imagePath, "Capture failed")
        XCTAssertEqual(record.uploadStatus, .skipped)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.imagePath))
    }

    func testScreenCaptureUsesClipboardModeActiveWhenCaptureStarted() async throws {
        preferences.clipboardMode = .image
        let controlledCapture = ControlledScreenCaptureService()
        let localCoordinator = CaptureCoordinator(
            preferences: preferences,
            historyStore: historyStore,
            captureService: controlledCapture,
            storageService: LocalStorageService(),
            ocrService: ocrService,
            clipboardService: clipboardService,
            uploadService: RcloneUploadService(validator: RcloneConfigValidator()),
            notificationService: notifications,
            permissionService: GrantedScreenRecordingPermission()
        )

        let task = Task { await localCoordinator.capture(kind: .fullScreen) }
        await controlledCapture.waitUntilStarted()
        preferences.clipboardMode = .ocrText
        let cgImage = makeRawImage()
        controlledCapture.finish(with: NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height)))
        await task.value

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(record.captureMode, .image)
        XCTAssertTrue(clipboardPasteboard.canReadItem(withDataConformingToTypes: NSImage.imageTypes))
        XCTAssertNil(clipboardPasteboard.string(forType: .string))
    }

    func testScreenCaptureStillRequiresScreenRecordingPermission() async throws {
        await coordinator.capture(kind: .fullScreen)

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(record.imagePath, "Capture blocked")
        XCTAssertEqual(record.uploadStatus, .failed)
        XCTAssertEqual(record.errorMessage, "Screen Recording permission is required before capture can be used.")
        XCTAssertTrue(try storedFiles().isEmpty)
    }

    func testNonDefaultEXIFOrientationIsSavedThumbnailClipboardAndAnnotationUpright() async throws {
        let formats: [(UTType, NSPasteboard.PasteboardType)] = [
            (.jpeg, NSPasteboard.PasteboardType(UTType.jpeg.identifier)),
            (.heic, NSPasteboard.PasteboardType(UTType.heic.identifier)),
            (.tiff, NSPasteboard.PasteboardType(UTType.tiff.identifier))
        ]

        for (index, format) in formats.enumerated() {
            let data = try makeImageData(type: format.0, orientation: 6)
            pasteboard.clearContents()
            XCTAssertTrue(pasteboard.setData(data, forType: format.1))

            await selectAndWaitForRecord(from: pasteboard, expectedCount: index + 1)

            XCTAssertEqual(historyStore.records.count, index + 1)
            let record = try XCTUnwrap(historyStore.records.first)
            XCTAssertEqual(record.captureMode, .camera)

            let savedImage = try XCTUnwrap(NSImage(contentsOfFile: record.imagePath))
            try assertUprightPortrait(savedImage)

            let thumbnailPath = try XCTUnwrap(record.thumbnailPath)
            let thumbnail = try XCTUnwrap(NSImage(contentsOfFile: thumbnailPath))
            let thumbnailSize = try pixelSize(of: thumbnail)
            XCTAssertLessThan(thumbnailSize.width, thumbnailSize.height)

            let clipboardImage = try XCTUnwrap(NSImage(pasteboard: clipboardPasteboard))
            try assertUprightPortrait(clipboardImage)
        }

        let annotationCoordinator = AnnotationCoordinator(
            historyStore: historyStore,
            exportService: AnnotationExportService(clipboardService: clipboardService)
        )
        annotationCoordinator.refreshAvailability()
        guard case .ready = annotationCoordinator.availability else {
            return XCTFail("Expected the imported photo to be available for annotation")
        }
    }

    func testOrientedPhotoIsUprightAsCameraImageEvenWhenOCRModeIsActive() async throws {
        preferences.clipboardMode = .ocrText
        let data = try makeImageData(type: .jpeg, orientation: 6)
        XCTAssertTrue(pasteboard.setData(data, forType: NSPasteboard.PasteboardType(UTType.jpeg.identifier)))

        await selectAndWaitForRecord(from: pasteboard, expectedCount: 1)

        XCTAssertNil(ocrService.receivedPixelSize)
        XCTAssertNil(clipboardPasteboard.string(forType: .string))
        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertNil(record.extractedText)
        XCTAssertEqual(record.captureMode, .camera)
        let savedImage = try XCTUnwrap(NSImage(contentsOfFile: record.imagePath))
        try assertUprightPortrait(savedImage)
        let clipboardImage = try XCTUnwrap(NSImage(pasteboard: clipboardPasteboard))
        try assertUprightPortrait(clipboardImage)
    }

    func testUnreadableImageDataProducesFailedRecord() async throws {
        XCTAssertTrue(pasteboard.setData(Data("not an image".utf8), forType: .png))

        await selectAndWaitForRecord(from: pasteboard, expectedCount: 1)

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(record.imagePath, "Capture failed")
        XCTAssertEqual(record.uploadStatus, .failed)
        XCTAssertNotNil(record.errorMessage)
        XCTAssertEqual(record.errorMessage, "The imported photo could not be read.")
        XCTAssertTrue(try storedFiles().isEmpty)
        XCTAssertTrue(notifications.savedPaths.isEmpty)
        XCTAssertFalse(clipboardPasteboard.canReadItem(withDataConformingToTypes: NSImage.imageTypes))
    }

    func testAppDelegateRoutesImageRequestToInstalledRequestorAndDeclinesText() {
        let delegate = AppDelegate()
        delegate.installPhotoImportRequestor(requestor)

        XCTAssertTrue(delegate.validRequestor(forSendType: nil, returnType: .png) as AnyObject? === requestor)
        XCTAssertTrue(delegate.validRequestor(forSendType: nil, returnType: NSPasteboard.PasteboardType("public.heic")) as AnyObject? === requestor)
        XCTAssertTrue(delegate.validRequestor(forSendType: nil, returnType: PhotoImportService.legacyTIFFType) as AnyObject? === requestor)
        XCTAssertNil(delegate.validRequestor(forSendType: nil, returnType: .string))
        XCTAssertNil(delegate.validRequestor(forSendType: nil, returnType: .fileURL))
    }

    func testUnsupportedTypesAreDeclined() async throws {
        XCTAssertNil(requestor.validRequestor(forSendType: nil, returnType: .string))
        XCTAssertNil(requestor.validRequestor(forSendType: nil, returnType: nil))
        XCTAssertNil(requestor.validRequestor(forSendType: nil, returnType: .fileURL))
        XCTAssertNotNil(requestor.validRequestor(forSendType: nil, returnType: .png))
        XCTAssertNotNil(requestor.validRequestor(forSendType: nil, returnType: NSPasteboard.PasteboardType("public.heic")))
        XCTAssertNotNil(requestor.validRequestor(forSendType: nil, returnType: .tiff))
        XCTAssertNotNil(requestor.validRequestor(forSendType: nil, returnType: .pdf))
        XCTAssertNotNil(requestor.validRequestor(forSendType: nil, returnType: PhotoImportService.legacyTIFFType))

        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.setString("plain text", forType: .string))
        XCTAssertFalse(requestor.readSelection(from: pasteboard))
        XCTAssertTrue(historyStore.records.isEmpty)
        XCTAssertTrue(try storedFiles().isEmpty)
    }
    func testCaptureModeCyclesThroughAllThreeModes() {
        var mode = CaptureClipboardMode.ocrText
        mode.cycle()
        XCTAssertEqual(mode, .image)
        mode.cycle()
        XCTAssertEqual(mode, .camera)
        mode.cycle()
        XCTAssertEqual(mode, .ocrText)

        preferences.clipboardMode = .ocrText
        preferences.toggleClipboardMode()
        XCTAssertEqual(preferences.clipboardMode, .image)
        preferences.toggleClipboardMode()
        XCTAssertEqual(preferences.clipboardMode, .camera)
        preferences.toggleClipboardMode()
        XCTAssertEqual(preferences.clipboardMode, .ocrText)
    }

    func testCameraModeMenuCaptureOpensChooserWithoutScreenCaptureWithAndWithoutPermission() throws {
        let permissions: [ScreenRecordingPermissionProviding] = [
            DeniedScreenRecordingPermission(),
            GrantedScreenRecordingPermission()
        ]

        for permission in permissions {
            preferences.clipboardMode = .camera
            let chooser = SpyCameraChooser()
            let captureService = CountingScreenCaptureService()
            let appState = makeAppState(
                cameraChooser: chooser,
                permissionService: permission,
                captureService: captureService
            )

            appState.performMenuCapture(kind: .regionInteractive)
            appState.performMenuCapture(kind: .fullScreen)
            appState.captureRegion()
            appState.captureFullScreen()

            XCTAssertEqual(chooser.presentCount, 4)
            XCTAssertEqual(captureService.captureCount, 0)
            XCTAssertTrue(historyStore.records.isEmpty)
            XCTAssertTrue(try storedFiles().isEmpty)
        }
    }

    func testCameraChooserMenuOffersOnlySystemContinuityCameraItem() throws {
        let menu = MenuCameraChooser().makeMenu()
        XCTAssertEqual(menu.items.count, 1)
        let item = try XCTUnwrap(menu.items.first)
        XCTAssertEqual(item.identifier, NSMenuItem.importFromDeviceIdentifier)
        XCTAssertNil(item.action)
        XCTAssertNil(item.target)
    }

    func testCameraModePhotoIsCopiedAsImageAndEligibleForAnnotation() async throws {
        preferences.clipboardMode = .camera
        let imageData = try makeImageData(type: .png)
        XCTAssertTrue(pasteboard.setData(imageData, forType: .png))

        await selectAndWaitForRecord(from: pasteboard, expectedCount: 1)

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(record.captureMode, .camera)
        XCTAssertEqual(record.uploadStatus, .skipped)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.imagePath))
        XCTAssertTrue(clipboardPasteboard.canReadItem(withDataConformingToTypes: NSImage.imageTypes))
        XCTAssertNil(clipboardPasteboard.string(forType: .string))

        let annotationCoordinator = AnnotationCoordinator(
            historyStore: historyStore,
            exportService: AnnotationExportService(clipboardService: clipboardService)
        )
        annotationCoordinator.refreshAvailability()
        guard case .ready = annotationCoordinator.availability else {
            return XCTFail("Expected the camera photo to be eligible for annotation")
        }
    }

    func testMultiImageHEICPhotoUsesPrimaryImageInsteadOfBeingRejectedAsScan() async throws {
        let data = try makeMultiImageHEICData()
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
        XCTAssertEqual(CGImageSourceGetPrimaryImageIndex(source), 0)
        XCTAssertTrue(pasteboard.setData(data, forType: NSPasteboard.PasteboardType(UTType.heic.identifier)))

        await selectAndWaitForRecord(from: pasteboard, expectedCount: 1)

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertNotEqual(record.imagePath, "Capture failed")
        XCTAssertEqual(record.uploadStatus, .skipped)
        XCTAssertEqual(record.captureMode, .camera)
        let savedImage = try XCTUnwrap(NSImage(contentsOfFile: record.imagePath))
        XCTAssertEqual(try pixelSize(of: savedImage).width, 40)
        XCTAssertEqual(try pixelSize(of: savedImage).height, 30)
        let clipboardImage = try XCTUnwrap(NSImage(pasteboard: clipboardPasteboard))
        XCTAssertEqual(try pixelSize(of: clipboardImage).width, 40)
        XCTAssertEqual(try pixelSize(of: clipboardImage).height, 30)
    }

    func testMultiPageTIFFProducesFailedRecordWithoutTruncation() async throws {
        let tiffData = try makeMultiPageTIFFData(pageCount: 2)
        XCTAssertTrue(pasteboard.setData(tiffData, forType: .tiff))

        await selectAndWaitForRecord(from: pasteboard, expectedCount: 1)

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(record.imagePath, "Capture failed")
        XCTAssertEqual(record.uploadStatus, .failed)
        XCTAssertEqual(
            record.errorMessage,
            "The imported document has 2 pages; multi-page scans are not supported."
        )
        XCTAssertTrue(try storedFiles().isEmpty)
        XCTAssertTrue(notifications.savedPaths.isEmpty)
        XCTAssertFalse(clipboardPasteboard.canReadItem(withDataConformingToTypes: NSImage.imageTypes))
    }

    func testMultiPagePDFProducesFailedRecordWithoutTruncation() async throws {
        let pdfData = try makePDFData(pageCount: 2)
        XCTAssertTrue(pasteboard.setData(pdfData, forType: .pdf))

        await selectAndWaitForRecord(from: pasteboard, expectedCount: 1)

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(record.imagePath, "Capture failed")
        XCTAssertEqual(record.uploadStatus, .failed)
        XCTAssertEqual(
            record.errorMessage,
            "The imported document has 2 pages; multi-page scans are not supported."
        )
        XCTAssertTrue(try storedFiles().isEmpty)
        XCTAssertTrue(notifications.savedPaths.isEmpty)
        XCTAssertFalse(clipboardPasteboard.canReadItem(withDataConformingToTypes: NSImage.imageTypes))
    }

}
