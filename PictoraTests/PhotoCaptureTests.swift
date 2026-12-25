import AppKit
import AVFoundation
import Combine
import ImageIO
import SwiftUI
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
private final class FakeCameraPermissionService: CameraPermissionProviding {
    var status: CameraAuthorizationStatus
    var requestCount = 0
    var openSystemSettingsCount = 0
    private var pendingCompletion: (@MainActor (Bool) -> Void)?

    init(status: CameraAuthorizationStatus) {
        self.status = status
    }

    func currentStatus() -> CameraAuthorizationStatus {
        status
    }

    func requestAccess(_ completion: @escaping @MainActor (Bool) -> Void) {
        requestCount += 1
        pendingCompletion = completion
    }

    func openSystemSettings() {
        openSystemSettingsCount += 1
    }

    func completeRequest(granted: Bool) {
        status = granted ? .authorized : .denied
        let completion = pendingCompletion
        pendingCompletion = nil
        completion?(granted)
    }
}

@MainActor
private final class FakeCameraCaptureSession: CameraCaptureSession {
    weak var delegate: CameraCaptureSessionDelegate?
    let previewView = NSView()

    var startCount = 0
    var stopCount = 0
    var selectedDeviceIDs: [String] = []
    var captureCount = 0

    func start() {
        startCount += 1
    }

    func stop() {
        stopCount += 1
    }

    func selectDevice(id: String) {
        selectedDeviceIDs.append(id)
    }

    func capturePhoto() {
        captureCount += 1
    }

    func pushDevices(_ devices: [CameraDeviceInfo]) {
        delegate?.cameraSession(self, didUpdateDevices: devices)
    }

    func setFramesFlowing(_ flowing: Bool) {
        delegate?.cameraSession(self, didSetFramesFlowing: flowing)
    }

    func completeCapture(data: Data) {
        delegate?.cameraSession(self, didCapturePhoto: data)
    }

    func fail(_ error: Error) {
        delegate?.cameraSession(self, didFail: error)
    }
}

@MainActor
private final class FakeCameraTimeoutScheduler: CameraCaptureTimeoutScheduling {
    private final class Token: CameraCaptureScheduledTask {
        var cancelled = false
        func cancel() {
            cancelled = true
        }
    }

    var delays: [TimeInterval] = []
    private var lastToken: Token?
    private var lastHandler: (@MainActor () -> Void)?

    var lastTokenCancelled: Bool {
        lastToken?.cancelled ?? false
    }

    func scheduleTimeout(after delay: TimeInterval, handler: @escaping @MainActor () -> Void) -> CameraCaptureScheduledTask {
        delays.append(delay)
        lastHandler = handler
        let token = Token()
        lastToken = token
        return token
    }

    func fire() {
        lastHandler?()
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
    private var clipboardPasteboard: NSPasteboard!
    private var clipboardService: ClipboardService!
    private var notifications: SpyCaptureNotifications!
    private var ocrService: StubTextRecognitionService!
    private var coordinator: CaptureCoordinator!
    private var decoder: PhotoDecoder!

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
        clipboardPasteboard = NSPasteboard(name: NSPasteboard.Name("PhotoCaptureTests-output-\(UUID().uuidString)"))
        clipboardPasteboard.clearContents()
        clipboardService = ClipboardService(pasteboard: clipboardPasteboard)
        notifications = SpyCaptureNotifications()
        ocrService = StubTextRecognitionService()
        decoder = PhotoDecoder()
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

    private func makeAppState(
        cameraPresenter: CameraCapturePresenting,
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
            cameraPresenter: cameraPresenter
        )
    }

    private func makeCameraWindow(
        session: FakeCameraCaptureSession,
        permission: FakeCameraPermissionService,
        scheduler: FakeCameraTimeoutScheduler,
        coordinator: CaptureCoordinator? = nil
    ) -> CameraCaptureWindowController {
        let targetCoordinator = coordinator ?? self.coordinator!
        let decoder = self.decoder!
        return CameraCaptureWindowController(
            preferences: preferences,
            permissionService: permission,
            session: session,
            scheduler: scheduler,
            onPhotoCaptured: { [weak targetCoordinator] data in
                guard let targetCoordinator else { return }
                Task { @MainActor in
                    await targetCoordinator.capturePhoto(data: data, decoder: decoder)
                }
            },
            onCaptureFailed: { [weak targetCoordinator] error in
                guard let targetCoordinator else { return }
                Task { @MainActor in
                    await targetCoordinator.capturePhotoFailed(error: error)
                }
            }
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

    private func waitForCaptureRecord(expectedCount: Int = 1, timeout: TimeInterval = 5) async {
        let expectation = expectation(description: "capture record \(expectedCount)")
        var cancellable: AnyCancellable?
        cancellable = historyStore.$records
            .sink { records in
                if records.count >= expectedCount {
                    expectation.fulfill()
                }
            }
        await fulfillment(of: [expectation], timeout: timeout)
        cancellable?.cancel()
    }

    private func startModelWithFrame(
        session: FakeCameraCaptureSession,
        permission: FakeCameraPermissionService,
        scheduler: FakeCameraTimeoutScheduler? = nil,
        devices: [CameraDeviceInfo] = [CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)]
    ) -> CameraCaptureController {
        let model = CameraCaptureController(
            session: session,
            permissionService: permission,
            preferences: preferences,
            scheduler: scheduler ?? FakeCameraTimeoutScheduler()
        )
        model.start()
        session.pushDevices(devices)
        session.setFramesFlowing(true)
        return model
    }

    // MARK: - Screen capture behaviour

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

    // MARK: - Mode and window presentation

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

    func testEveryCameraModeTriggerPresentsSingleWindowAndNeverStartsScreenCapture() throws {
        let screenPermissions: [ScreenRecordingPermissionProviding] = [
            DeniedScreenRecordingPermission(),
            GrantedScreenRecordingPermission()
        ]

        for screenPermission in screenPermissions {
            preferences.clipboardMode = .camera
            let session = FakeCameraCaptureSession()
            let permission = FakeCameraPermissionService(status: .authorized)
            let controller = makeCameraWindow(session: session, permission: permission, scheduler: FakeCameraTimeoutScheduler())
            let captureService = CountingScreenCaptureService()
            let appState = makeAppState(
                cameraPresenter: controller,
                permissionService: screenPermission,
                captureService: captureService
            )

            appState.performMenuCapture(kind: .regionInteractive)
            appState.performMenuCapture(kind: .fullScreen)
            appState.captureRegion()
            appState.captureFullScreen()

            XCTAssertEqual(session.startCount, 1)
            XCTAssertEqual(permission.requestCount, 0)
            XCTAssertEqual(captureService.captureCount, 0)
            XCTAssertTrue(historyStore.records.isEmpty)
            XCTAssertTrue(try storedFiles().isEmpty)
            XCTAssertTrue(controller.window?.isVisible == true)
            let visibleCameraWindows = NSApp.windows.filter { $0.title == "Pictora Camera" && $0.isVisible }
            XCTAssertEqual(visibleCameraWindows.count, 1)

            appState.shutdownCameraCapture()
            XCTAssertEqual(session.stopCount, 1)
            XCTAssertFalse(controller.window?.isVisible == true)
        }
    }

    // MARK: - Camera permission

    func testCameraPermissionAlreadyGrantedStartsCameraWithoutRequesting() {
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .authorized)
        let model = CameraCaptureController(
            session: session,
            permissionService: permission,
            preferences: preferences,
            scheduler: FakeCameraTimeoutScheduler()
        )

        XCTAssertEqual(permission.requestCount, 0)
        XCTAssertEqual(session.startCount, 0)
        model.start()

        XCTAssertEqual(permission.requestCount, 0)
        XCTAssertEqual(session.startCount, 1)
        XCTAssertEqual(model.permissionState, .authorized)
        model.cancel()
        XCTAssertEqual(session.stopCount, 1)
    }

    func testCameraPermissionRequestedOnlyWhenCameraModeFirstUsed() {
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .notDetermined)
        let controller = makeCameraWindow(session: session, permission: permission, scheduler: FakeCameraTimeoutScheduler())

        XCTAssertEqual(permission.requestCount, 0)
        XCTAssertEqual(session.startCount, 0)

        controller.present()
        XCTAssertEqual(permission.requestCount, 1)
        XCTAssertEqual(session.startCount, 0)
        XCTAssertEqual(controller.model.permissionState, .requesting)
        XCTAssertFalse(controller.model.canCapture)

        controller.present()
        XCTAssertEqual(permission.requestCount, 1)
        XCTAssertEqual(session.startCount, 0)

        permission.completeRequest(granted: true)
        XCTAssertEqual(controller.model.permissionState, .authorized)
        XCTAssertEqual(session.startCount, 1)

        controller.shutdown()
        XCTAssertEqual(session.stopCount, 1)

        controller.present()
        XCTAssertEqual(permission.requestCount, 1)
        XCTAssertEqual(session.startCount, 2)
        controller.shutdown()
    }

    func testCameraPermissionRequestDeniedDoesNotStartCamera() {
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .notDetermined)
        let model = CameraCaptureController(
            session: session,
            permissionService: permission,
            preferences: preferences,
            scheduler: FakeCameraTimeoutScheduler()
        )

        model.start()
        XCTAssertEqual(permission.requestCount, 1)
        permission.completeRequest(granted: false)

        XCTAssertEqual(model.permissionState, .denied)
        XCTAssertEqual(session.startCount, 0)
        XCTAssertFalse(model.canCapture)
        XCTAssertTrue(model.statusMessage?.contains("denied") == true)
        model.cancel()
        XCTAssertEqual(session.stopCount, 0)
    }

    func testCameraPermissionDeniedAndRestrictedShowMessageAndOfferSettings() {
        let statuses: [(CameraAuthorizationStatus, CameraCapturePermissionState)] = [
            (.denied, .denied),
            (.restricted, .restricted)
        ]

        for (status, expectedState) in statuses {
            let session = FakeCameraCaptureSession()
            let permission = FakeCameraPermissionService(status: status)
            let model = CameraCaptureController(
                session: session,
                permissionService: permission,
                preferences: preferences,
                scheduler: FakeCameraTimeoutScheduler()
            )

            model.start()
            XCTAssertEqual(model.permissionState, expectedState)
            XCTAssertEqual(permission.requestCount, 0)
            XCTAssertEqual(session.startCount, 0)
            XCTAssertFalse(model.canCapture)
            XCTAssertNotNil(model.statusMessage)

            model.openSystemSettings()
            XCTAssertEqual(permission.openSystemSettingsCount, 1)
            model.cancel()
            XCTAssertEqual(session.stopCount, 0)
        }
    }

    func testCameraPermissionCheckAgainStartsCameraAfterGrant() {
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .denied)
        let model = CameraCaptureController(
            session: session,
            permissionService: permission,
            preferences: preferences,
            scheduler: FakeCameraTimeoutScheduler()
        )

        model.start()
        XCTAssertEqual(model.permissionState, .denied)
        XCTAssertEqual(session.startCount, 0)

        permission.status = .authorized
        model.checkPermissionAgain()
        XCTAssertEqual(model.permissionState, .authorized)
        XCTAssertEqual(session.startCount, 1)
        model.cancel()
    }

    // MARK: - Device choice, late arrival and disconnection

    func testCameraPreselectsLastUsedThenContinuityThenDefaultAndRemembersChoice() {
        let devices = [
            CameraDeviceInfo(id: "facetime", name: "FaceTime HD Camera", isContinuityCamera: false),
            CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true),
            CameraDeviceInfo(id: "obs", name: "OBS Virtual Camera", isContinuityCamera: false)
        ]

        preferences.lastUsedCameraID = "obs"
        let lastUsedSession = FakeCameraCaptureSession()
        let lastUsedPermission = FakeCameraPermissionService(status: .authorized)
        let lastUsedModel = startModelWithFrame(
            session: lastUsedSession,
            permission: lastUsedPermission,
            devices: devices
        )
        XCTAssertEqual(lastUsedModel.selectedDeviceID, "obs")
        XCTAssertEqual(lastUsedSession.selectedDeviceIDs, ["obs"])

        lastUsedModel.selectDevice(id: "iphone")
        XCTAssertEqual(preferences.lastUsedCameraID, "iphone")
        XCTAssertEqual(lastUsedSession.selectedDeviceIDs, ["obs", "iphone"])
        XCTAssertFalse(lastUsedModel.isFramesFlowing)
        XCTAssertFalse(lastUsedModel.canCapture)
        lastUsedModel.cancel()

        let rememberedSession = FakeCameraCaptureSession()
        let rememberedModel = startModelWithFrame(
            session: rememberedSession,
            permission: FakeCameraPermissionService(status: .authorized),
            devices: devices
        )
        XCTAssertEqual(rememberedModel.selectedDeviceID, "iphone")
        XCTAssertEqual(rememberedSession.selectedDeviceIDs, ["iphone"])
        rememberedModel.cancel()

        preferences.lastUsedCameraID = nil
        let continuitySession = FakeCameraCaptureSession()
        let continuityModel = startModelWithFrame(
            session: continuitySession,
            permission: FakeCameraPermissionService(status: .authorized),
            devices: devices
        )
        XCTAssertEqual(continuityModel.selectedDeviceID, "iphone")
        XCTAssertEqual(continuitySession.selectedDeviceIDs, ["iphone"])
        continuityModel.cancel()

        let defaultSession = FakeCameraCaptureSession()
        let defaultModel = startModelWithFrame(
            session: defaultSession,
            permission: FakeCameraPermissionService(status: .authorized),
            devices: Array(devices.prefix(1))
        )
        XCTAssertEqual(defaultModel.selectedDeviceID, "facetime")
        XCTAssertEqual(defaultSession.selectedDeviceIDs, ["facetime"])
        defaultModel.cancel()
    }

    func testLateArrivingCameraUpdatesListAndAutoSelectsWhenNoDeviceWasPresent() {
        let session = FakeCameraCaptureSession()
        let model = CameraCaptureController(
            session: session,
            permissionService: FakeCameraPermissionService(status: .authorized),
            preferences: preferences,
            scheduler: FakeCameraTimeoutScheduler()
        )
        model.start()
        session.pushDevices([])
        XCTAssertTrue(model.devices.isEmpty)
        XCTAssertNil(model.selectedDeviceID)
        XCTAssertFalse(model.canCapture)
        XCTAssertTrue(model.statusMessage?.contains("No cameras") == true)

        let iphone = CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)
        session.pushDevices([iphone])
        XCTAssertEqual(model.devices, [iphone])
        XCTAssertEqual(model.selectedDeviceID, "iphone")
        XCTAssertEqual(session.selectedDeviceIDs, ["iphone"])
        XCTAssertFalse(model.canCapture)

        let faceTime = CameraDeviceInfo(id: "facetime", name: "FaceTime HD Camera", isContinuityCamera: false)
        session.pushDevices([iphone, faceTime])
        XCTAssertEqual(model.devices, [iphone, faceTime])
        XCTAssertEqual(model.selectedDeviceID, "iphone")

        session.setFramesFlowing(true)
        XCTAssertTrue(model.canCapture)
        model.cancel()

        let fallbackSession = FakeCameraCaptureSession()
        let fallbackModel = startModelWithFrame(
            session: fallbackSession,
            permission: FakeCameraPermissionService(status: .authorized),
            devices: [faceTime]
        )
        XCTAssertEqual(fallbackModel.selectedDeviceID, "facetime")
        fallbackSession.pushDevices([faceTime, iphone])
        XCTAssertEqual(fallbackModel.devices, [faceTime, iphone])
        XCTAssertEqual(fallbackModel.selectedDeviceID, "iphone")
        XCTAssertEqual(fallbackSession.selectedDeviceIDs, ["facetime", "iphone"])
        XCTAssertFalse(fallbackModel.canCapture)
        fallbackModel.cancel()
    }

    func testCameraDisconnectionUpdatesListAndFallsBackUntilFramesFlow() {
        preferences.lastUsedCameraID = "iphone"
        let iphone = CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)
        let faceTime = CameraDeviceInfo(id: "facetime", name: "FaceTime HD Camera", isContinuityCamera: false)
        let session = FakeCameraCaptureSession()
        let model = startModelWithFrame(
            session: session,
            permission: FakeCameraPermissionService(status: .authorized),
            devices: [faceTime, iphone]
        )
        XCTAssertEqual(model.selectedDeviceID, "iphone")
        XCTAssertTrue(model.canCapture)

        session.setFramesFlowing(false)
        session.pushDevices([faceTime])
        XCTAssertEqual(model.devices, [faceTime])
        XCTAssertEqual(model.selectedDeviceID, "facetime")
        XCTAssertEqual(session.selectedDeviceIDs, ["iphone", "facetime"])
        XCTAssertFalse(model.canCapture)

        session.setFramesFlowing(true)
        XCTAssertTrue(model.canCapture)

        session.setFramesFlowing(false)
        session.pushDevices([])
        XCTAssertTrue(model.devices.isEmpty)
        XCTAssertNil(model.selectedDeviceID)
        XCTAssertFalse(model.canCapture)
        XCTAssertTrue(model.statusMessage?.contains("No cameras") == true)
        model.cancel()
    }

    // MARK: - Capture timing, return key, cancellation and failure

    func testCaptureBlockedUntilFramesFlow() throws {
        let session = FakeCameraCaptureSession()
        let model = CameraCaptureController(
            session: session,
            permissionService: FakeCameraPermissionService(status: .authorized),
            preferences: preferences,
            scheduler: FakeCameraTimeoutScheduler()
        )
        model.start()
        session.pushDevices([CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)])
        XCTAssertEqual(model.selectedDeviceID, "iphone")
        XCTAssertFalse(model.isFramesFlowing)
        XCTAssertFalse(model.canCapture)

        model.capture()
        XCTAssertEqual(session.captureCount, 0)

        session.setFramesFlowing(true)
        XCTAssertTrue(model.canCapture)
        let captureData = try makeImageData(type: .jpeg)
        model.capture()
        XCTAssertEqual(session.captureCount, 1)
        session.completeCapture(data: captureData)
        XCTAssertEqual(session.stopCount, 1)
    }

    func testNoFirstFrameTimesOutShowsErrorAndAllowsPickingCameraAgain() {
        let iphone = CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)
        let session = FakeCameraCaptureSession()
        let scheduler = FakeCameraTimeoutScheduler()
        let model = CameraCaptureController(
            session: session,
            permissionService: FakeCameraPermissionService(status: .authorized),
            preferences: preferences,
            scheduler: scheduler
        )
        var outcomes: [CameraCaptureOutcome] = []
        model.onFinish = { outcomes.append($0) }
        model.start()
        session.pushDevices([iphone])
        XCTAssertEqual(model.selectedDeviceID, "iphone")
        XCTAssertFalse(model.isFramesFlowing)
        XCTAssertGreaterThanOrEqual(CameraCaptureController.startupTimeout, 10)
        XCTAssertEqual(scheduler.delays, [CameraCaptureController.startupTimeout])

        scheduler.fire()
        scheduler.fire()

        XCTAssertTrue(outcomes.isEmpty)
        XCTAssertEqual(model.errorMessage, CameraCaptureError.startupTimedOut.localizedDescription)
        XCTAssertNil(model.selectedDeviceID)
        XCTAssertFalse(model.canCapture)
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertNil(session.delegate)

        model.selectDevice(id: "iphone")
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.selectedDeviceID, "iphone")
        XCTAssertEqual(session.startCount, 2)
        XCTAssertEqual(session.selectedDeviceIDs, ["iphone", "iphone"])
        XCTAssertEqual(scheduler.delays, [CameraCaptureController.startupTimeout, CameraCaptureController.startupTimeout])
        session.setFramesFlowing(true)
        XCTAssertTrue(scheduler.lastTokenCancelled)
        XCTAssertTrue(model.canCapture)

        model.cancel()
        XCTAssertEqual(outcomes.count, 1)
        guard case .cancelled = outcomes[0] else {
            return XCTFail("Expected cancellation after recovery")
        }
    }

    func testNoFirstFrameTimeoutLeavesWindowOpenWithoutHistoryRecord() throws {
        let iphone = CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .authorized)
        let scheduler = FakeCameraTimeoutScheduler()
        let controller = makeCameraWindow(session: session, permission: permission, scheduler: scheduler)
        controller.present()
        session.pushDevices([iphone])
        XCTAssertTrue(controller.window?.isVisible == true)
        XCTAssertEqual(controller.model.selectedDeviceID, "iphone")

        scheduler.fire()

        XCTAssertTrue(historyStore.records.isEmpty)
        XCTAssertTrue(try storedFiles().isEmpty)
        XCTAssertEqual(controller.model.errorMessage, CameraCaptureError.startupTimedOut.localizedDescription)
        XCTAssertFalse(controller.model.canCapture)
        XCTAssertTrue(controller.window?.isVisible == true)
        XCTAssertEqual(session.stopCount, 1)

        controller.model.selectDevice(id: "iphone")
        XCTAssertNil(controller.model.errorMessage)
        session.setFramesFlowing(true)
        XCTAssertTrue(controller.model.canCapture)
        controller.model.cancel()
        XCTAssertTrue(historyStore.records.isEmpty)
        XCTAssertTrue(try storedFiles().isEmpty)
    }

    func testRepeatedReturnTakesSinglePhotoAndDeliversIt() throws {
        let session = FakeCameraCaptureSession()
        let scheduler = FakeCameraTimeoutScheduler()
        let model = startModelWithFrame(
            session: session,
            permission: FakeCameraPermissionService(status: .authorized),
            scheduler: scheduler
        )
        var outcomes: [CameraCaptureOutcome] = []
        model.onFinish = { outcomes.append($0) }

        let photoData = try makeImageData(type: .jpeg)
        model.capture()
        model.capture()
        model.capture()

        XCTAssertEqual(session.captureCount, 1)
        XCTAssertEqual(scheduler.delays, [CameraCaptureController.startupTimeout, CameraCaptureController.captureTimeout])
        XCTAssertTrue(model.isCapturing)
        XCTAssertFalse(model.canCapture)

        session.completeCapture(data: photoData)
        XCTAssertEqual(outcomes.count, 1)
        guard case .photo(let returnedData) = outcomes.first else {
            return XCTFail("Expected the captured photo data")
        }
        XCTAssertEqual(returnedData, photoData)
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertEqual(scheduler.lastTokenCancelled, true)
        XCTAssertFalse(model.canCapture)

        model.capture()
        XCTAssertEqual(session.captureCount, 1)
        XCTAssertEqual(outcomes.count, 1)
    }

    func testCancelLeavesNoPhotoAndReleasesCamera() {
        let session = FakeCameraCaptureSession()
        let model = startModelWithFrame(
            session: session,
            permission: FakeCameraPermissionService(status: .authorized)
        )
        var outcomes: [CameraCaptureOutcome] = []
        model.onFinish = { outcomes.append($0) }

        model.cancel()
        model.cancel()

        XCTAssertEqual(outcomes.count, 1)
        guard case .cancelled = outcomes[0] else {
            return XCTFail("Expected cancellation")
        }
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertFalse(model.canCapture)
        XCTAssertNil(session.delegate)
    }

    func testCaptureFailureReleasesCameraAndReportsFailure() {
        let session = FakeCameraCaptureSession()
        let scheduler = FakeCameraTimeoutScheduler()
        let model = startModelWithFrame(
            session: session,
            permission: FakeCameraPermissionService(status: .authorized),
            scheduler: scheduler
        )
        var outcomes: [CameraCaptureOutcome] = []
        model.onFinish = { outcomes.append($0) }

        model.capture()
        session.fail(CameraCaptureError.captureUnavailable)
        session.fail(CameraCaptureError.noCameraAvailable)

        XCTAssertEqual(outcomes.count, 1)
        guard case .failure(let error) = outcomes[0] else {
            return XCTFail("Expected capture failure")
        }
        XCTAssertEqual(error.localizedDescription, CameraCaptureError.captureUnavailable.localizedDescription)
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertEqual(scheduler.lastTokenCancelled, true)
    }

    func testCaptureTimeoutReleasesCameraReportsTimeoutAndIgnoresLatePhoto() throws {
        let session = FakeCameraCaptureSession()
        let scheduler = FakeCameraTimeoutScheduler()
        let model = startModelWithFrame(
            session: session,
            permission: FakeCameraPermissionService(status: .authorized),
            scheduler: scheduler
        )
        var outcomes: [CameraCaptureOutcome] = []
        model.onFinish = { outcomes.append($0) }

        model.capture()
        XCTAssertEqual(scheduler.delays, [CameraCaptureController.startupTimeout, CameraCaptureController.captureTimeout])
        scheduler.fire()
        scheduler.fire()

        XCTAssertEqual(outcomes.count, 1)
        guard case .failure(let error) = outcomes[0] else {
            return XCTFail("Expected timeout failure")
        }
        XCTAssertEqual(error.localizedDescription, CameraCaptureError.captureTimedOut.localizedDescription)
        XCTAssertEqual(session.stopCount, 1)

        session.completeCapture(data: try makeImageData(type: .jpeg))
        XCTAssertEqual(outcomes.count, 1)
        XCTAssertEqual(session.stopCount, 1)
    }

    func testEscapeCancelsWhileCameraPermissionRequestIsPending() {
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .notDetermined)
        let model = CameraCaptureController(
            session: session,
            permissionService: permission,
            preferences: preferences,
            scheduler: FakeCameraTimeoutScheduler()
        )
        var outcomes: [CameraCaptureOutcome] = []
        model.onFinish = { outcomes.append($0) }
        model.start()
        XCTAssertEqual(model.permissionState, .requesting)
        XCTAssertEqual(permission.requestCount, 1)

        let hostingView = NSHostingView(rootView: CameraCaptureView(model: model))
        hostingView.frame = NSRect(x: 0, y: 0, width: 600, height: 480)
        let window = NSWindow(
            contentRect: hostingView.frame,
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()

        let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false,
            keyCode: 53
        )!

        XCTAssertTrue(hostingView.performKeyEquivalent(with: event))
        XCTAssertEqual(outcomes.count, 1)
        guard case .cancelled = outcomes[0] else {
            return XCTFail("Expected Escape to cancel while waiting for permission")
        }
        _ = window
    }

    func testStartupErrorShowsMessageReleasesCameraWithoutCompletion() {
        let session = FakeCameraCaptureSession()
        let model = CameraCaptureController(
            session: session,
            permissionService: FakeCameraPermissionService(status: .authorized),
            preferences: preferences,
            scheduler: FakeCameraTimeoutScheduler()
        )
        var outcomes: [CameraCaptureOutcome] = []
        model.onFinish = { outcomes.append($0) }
        model.start()
        session.pushDevices([CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)])

        session.fail(CameraCaptureError.configurationFailed("The selected camera could not be added."))
        XCTAssertTrue(outcomes.isEmpty)
        XCTAssertEqual(model.errorMessage, "The selected camera could not be added.")
        XCTAssertFalse(model.canCapture)
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertNil(session.delegate)

        model.cancel()
        XCTAssertEqual(outcomes.count, 1)
        guard case .cancelled = outcomes[0] else {
            return XCTFail("Expected cancellation after startup error")
        }
        XCTAssertEqual(session.stopCount, 1)
    }

    // MARK: - Photo processing and window exits

    func testCameraPhotoReachesCameraProcessingUprightAsImageRegardlessOfActiveMode() async throws {
        preferences.clipboardMode = .camera
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .authorized)
        let scheduler = FakeCameraTimeoutScheduler()
        let controller = makeCameraWindow(session: session, permission: permission, scheduler: scheduler)
        let captureService = CountingScreenCaptureService()
        let appState = makeAppState(
            cameraPresenter: controller,
            permissionService: DeniedScreenRecordingPermission(),
            captureService: captureService
        )

        appState.performMenuCapture(kind: .fullScreen)
        session.pushDevices([CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)])
        session.setFramesFlowing(true)
        XCTAssertEqual(captureService.captureCount, 0)
        XCTAssertTrue(controller.model.canCapture)

        preferences.clipboardMode = .ocrText
        let orientedData = try makeImageData(type: .jpeg, orientation: 6)
        controller.model.capture()
        session.completeCapture(data: orientedData)
        await waitForCaptureRecord()

        XCTAssertEqual(historyStore.records.count, 1)
        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(record.captureMode, .camera)
        XCTAssertNil(record.extractedText)
        XCTAssertNil(ocrService.receivedPixelSize)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.imagePath))
        let thumbnailPath = try XCTUnwrap(record.thumbnailPath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: thumbnailPath))

        let savedImage = try XCTUnwrap(NSImage(contentsOfFile: record.imagePath))
        try assertUprightPortrait(savedImage)
        let thumbnail = try XCTUnwrap(NSImage(contentsOfFile: thumbnailPath))
        let thumbnailSize = try pixelSize(of: thumbnail)
        XCTAssertLessThan(thumbnailSize.width, thumbnailSize.height)
        let clipboardImage = try XCTUnwrap(NSImage(pasteboard: clipboardPasteboard))
        try assertUprightPortrait(clipboardImage)
        XCTAssertNil(clipboardPasteboard.string(forType: .string))

        let annotationCoordinator = AnnotationCoordinator(
            historyStore: historyStore,
            exportService: AnnotationExportService(clipboardService: clipboardService)
        )
        annotationCoordinator.refreshAvailability()
        guard case .ready = annotationCoordinator.availability else {
            return XCTFail("Expected the camera photo to be eligible for annotation")
        }

        XCTAssertEqual(session.stopCount, 1)
        XCTAssertEqual(scheduler.lastTokenCancelled, true)
        XCTAssertFalse(controller.window?.isVisible == true)
        XCTAssertEqual(captureService.captureCount, 0)
    }

    func testCameraCaptureFailureProducesFailedRecordAndClosesWindow() async throws {
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .authorized)
        let controller = makeCameraWindow(session: session, permission: permission, scheduler: FakeCameraTimeoutScheduler())
        controller.present()
        session.pushDevices([CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)])
        session.setFramesFlowing(true)

        controller.model.capture()
        session.fail(CameraCaptureError.captureUnavailable)
        await waitForCaptureRecord()

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(record.imagePath, "Capture failed")
        XCTAssertEqual(record.uploadStatus, .failed)
        XCTAssertEqual(record.errorMessage, CameraCaptureError.captureUnavailable.localizedDescription)
        XCTAssertTrue(try storedFiles().isEmpty)
        XCTAssertTrue(notifications.savedPaths.isEmpty)
        XCTAssertFalse(clipboardPasteboard.canReadItem(withDataConformingToTypes: NSImage.imageTypes))
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertFalse(controller.window?.isVisible == true)
    }

    func testUnreadableDeliveredPhotoProducesFailedRecord() async throws {
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .authorized)
        let controller = makeCameraWindow(session: session, permission: permission, scheduler: FakeCameraTimeoutScheduler())
        controller.present()
        session.pushDevices([CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)])
        session.setFramesFlowing(true)

        controller.model.capture()
        session.completeCapture(data: Data("not an image".utf8))
        await waitForCaptureRecord()

        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(record.imagePath, "Capture failed")
        XCTAssertEqual(record.uploadStatus, .failed)
        XCTAssertEqual(record.errorMessage, "The captured photo could not be read.")
        XCTAssertTrue(try storedFiles().isEmpty)
        XCTAssertTrue(notifications.savedPaths.isEmpty)
        XCTAssertEqual(session.stopCount, 1)
    }

    func testClosingCameraWindowCancelsWithoutRecordAndReleasesCamera() throws {
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .authorized)
        let controller = makeCameraWindow(session: session, permission: permission, scheduler: FakeCameraTimeoutScheduler())
        controller.present()
        session.pushDevices([CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)])
        session.setFramesFlowing(true)

        controller.window?.close()

        XCTAssertEqual(session.stopCount, 1)
        XCTAssertFalse(controller.window?.isVisible == true)
        XCTAssertTrue(historyStore.records.isEmpty)
        XCTAssertTrue(try storedFiles().isEmpty)
        controller.shutdown()
        XCTAssertEqual(session.stopCount, 1)
    }

    func testCameraShutdownOnQuitReleasesCameraWithoutRecord() throws {
        preferences.clipboardMode = .camera
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .authorized)
        let controller = makeCameraWindow(session: session, permission: permission, scheduler: FakeCameraTimeoutScheduler())
        let appState = makeAppState(
            cameraPresenter: controller,
            permissionService: DeniedScreenRecordingPermission(),
            captureService: CountingScreenCaptureService()
        )

        appState.captureFullScreen()
        session.pushDevices([CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)])
        session.setFramesFlowing(true)
        XCTAssertEqual(session.startCount, 1)

        appState.shutdownCameraCapture()
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertFalse(controller.window?.isVisible == true)
        XCTAssertTrue(historyStore.records.isEmpty)
        XCTAssertTrue(try storedFiles().isEmpty)
    }

    func testCameraRecoversAfterErrorBySelectingSameOrAnotherCamera() {
        let iphone = CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)
        let faceTime = CameraDeviceInfo(id: "facetime", name: "FaceTime HD Camera", isContinuityCamera: false)
        let session = FakeCameraCaptureSession()
        let model = startModelWithFrame(
            session: session,
            permission: FakeCameraPermissionService(status: .authorized),
            devices: [iphone, faceTime]
        )
        XCTAssertEqual(model.selectedDeviceID, "iphone")
        XCTAssertTrue(model.canCapture)

        session.fail(CameraCaptureError.sessionRuntimeError("boom"))
        XCTAssertEqual(model.errorMessage, "The camera stopped working: boom")
        XCTAssertNil(model.selectedDeviceID)
        XCTAssertFalse(model.canCapture)
        XCTAssertEqual(model.devices, [iphone, faceTime])
        XCTAssertEqual(session.stopCount, 1)

        model.selectDevice(id: "iphone")
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.selectedDeviceID, "iphone")
        XCTAssertEqual(session.startCount, 2)
        XCTAssertEqual(session.selectedDeviceIDs, ["iphone", "iphone"])
        session.setFramesFlowing(true)
        XCTAssertTrue(model.canCapture)

        session.fail(CameraCaptureError.sessionInterrupted)
        XCTAssertEqual(model.errorMessage, CameraCaptureError.sessionInterrupted.localizedDescription)
        XCTAssertNil(model.selectedDeviceID)
        XCTAssertEqual(session.stopCount, 2)

        model.selectDevice(id: "facetime")
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.selectedDeviceID, "facetime")
        XCTAssertEqual(session.startCount, 3)
        XCTAssertEqual(session.selectedDeviceIDs, ["iphone", "iphone", "facetime"])
        session.setFramesFlowing(true)
        XCTAssertTrue(model.canCapture)

        model.cancel()
        XCTAssertEqual(session.stopCount, 3)
    }

    func testCameraRuntimeErrorBeforeFramesShowsMessageAndRecoversOnSameCamera() {
        let iphone = CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)
        let session = FakeCameraCaptureSession()
        let model = CameraCaptureController(
            session: session,
            permissionService: FakeCameraPermissionService(status: .authorized),
            preferences: preferences,
            scheduler: FakeCameraTimeoutScheduler()
        )
        var outcomes: [CameraCaptureOutcome] = []
        model.onFinish = { outcomes.append($0) }
        model.start()
        session.pushDevices([iphone])
        XCTAssertFalse(model.isFramesFlowing)
        XCTAssertEqual(model.selectedDeviceID, "iphone")

        session.fail(CameraCaptureError.sessionRuntimeError("No frames arrived."))
        XCTAssertTrue(outcomes.isEmpty)
        XCTAssertEqual(model.errorMessage, "The camera stopped working: No frames arrived.")
        XCTAssertNil(model.selectedDeviceID)
        XCTAssertFalse(model.canCapture)
        XCTAssertEqual(session.stopCount, 1)

        model.selectDevice(id: "iphone")
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.selectedDeviceID, "iphone")
        XCTAssertEqual(session.startCount, 2)
        XCTAssertEqual(session.selectedDeviceIDs, ["iphone", "iphone"])
        XCTAssertFalse(model.canCapture)
        session.setFramesFlowing(true)
        XCTAssertTrue(model.canCapture)
        model.cancel()
        XCTAssertEqual(session.stopCount, 2)
    }

    func testDeviceLossDuringCaptureFailsPromptlyWithoutSwitching() throws {
        let iphone = CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)
        let faceTime = CameraDeviceInfo(id: "facetime", name: "FaceTime HD Camera", isContinuityCamera: false)
        let session = FakeCameraCaptureSession()
        let model = startModelWithFrame(
            session: session,
            permission: FakeCameraPermissionService(status: .authorized),
            devices: [iphone, faceTime]
        )
        var outcomes: [CameraCaptureOutcome] = []
        model.onFinish = { outcomes.append($0) }

        model.capture()
        XCTAssertEqual(session.captureCount, 1)
        session.setFramesFlowing(false)
        session.pushDevices([faceTime])

        XCTAssertEqual(outcomes.count, 1)
        guard case .failure(let error) = outcomes[0] else {
            return XCTFail("Expected device loss to fail the capture")
        }
        XCTAssertEqual(error.localizedDescription, CameraCaptureError.selectedCameraDisconnected.localizedDescription)
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertEqual(session.selectedDeviceIDs, ["iphone"])
        XCTAssertFalse(model.canCapture)

        session.completeCapture(data: try makeImageData(type: .jpeg))
        XCTAssertEqual(outcomes.count, 1)
    }

    func testDeviceListChangeDuringCaptureDoesNotSwitchCamera() throws {
        let faceTime = CameraDeviceInfo(id: "facetime", name: "FaceTime HD Camera", isContinuityCamera: false)
        let iphone = CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)
        let session = FakeCameraCaptureSession()
        let model = startModelWithFrame(
            session: session,
            permission: FakeCameraPermissionService(status: .authorized),
            devices: [faceTime]
        )
        XCTAssertEqual(model.selectedDeviceID, "facetime")
        var outcomes: [CameraCaptureOutcome] = []
        model.onFinish = { outcomes.append($0) }

        model.capture()
        session.pushDevices([faceTime, iphone])

        XCTAssertTrue(outcomes.isEmpty)
        XCTAssertEqual(model.selectedDeviceID, "facetime")
        XCTAssertEqual(session.selectedDeviceIDs, ["facetime"])
        XCTAssertEqual(session.captureCount, 1)

        let photoData = try makeImageData(type: .jpeg)
        session.completeCapture(data: photoData)
        XCTAssertEqual(outcomes.count, 1)
        guard case .photo(let data) = outcomes[0] else {
            return XCTFail("Expected the in-flight capture to finish")
        }
        XCTAssertEqual(data, photoData)
    }

    func testDeviceLossDuringCaptureProducesOneFailedRecordAndClosesWindow() async throws {
        let iphone = CameraDeviceInfo(id: "iphone", name: "iPhone Camera", isContinuityCamera: true)
        let faceTime = CameraDeviceInfo(id: "facetime", name: "FaceTime HD Camera", isContinuityCamera: false)
        let session = FakeCameraCaptureSession()
        let permission = FakeCameraPermissionService(status: .authorized)
        let controller = makeCameraWindow(session: session, permission: permission, scheduler: FakeCameraTimeoutScheduler())
        controller.present()
        session.pushDevices([iphone, faceTime])
        session.setFramesFlowing(true)

        controller.model.capture()
        session.pushDevices([faceTime])
        await waitForCaptureRecord()

        XCTAssertEqual(historyStore.records.count, 1)
        let record = try XCTUnwrap(historyStore.records.first)
        XCTAssertEqual(record.imagePath, "Capture failed")
        XCTAssertEqual(record.errorMessage, CameraCaptureError.selectedCameraDisconnected.localizedDescription)
        XCTAssertTrue(try storedFiles().isEmpty)
        XCTAssertEqual(session.selectedDeviceIDs, ["iphone"])
        XCTAssertEqual(session.stopCount, 1)
        XCTAssertFalse(controller.window?.isVisible == true)
    }

    // MARK: - Decoding

    func testPhotoDecoderUsesPrimaryImageOfMultiImageHEIC() throws {
        let data = try makeMultiImageHEICData()
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
        XCTAssertEqual(CGImageSourceGetPrimaryImageIndex(source), 0)

        let image = try decoder.decodeImage(data: data)
        let size = try pixelSize(of: image)
        XCTAssertEqual(size.width, 40)
        XCTAssertEqual(size.height, 30)
    }

    func testLargestPhotoDimensionsSelectsLargestSupportedSize() {
        let dimensions = [
            CMVideoDimensions(width: 640, height: 480),
            CMVideoDimensions(width: 1280, height: 720),
            CMVideoDimensions(width: 1920, height: 1080),
            CMVideoDimensions(width: 1920, height: 1440)
        ]
        let largest = AVCameraCaptureSession.largestPhotoDimensions(in: dimensions)
        XCTAssertEqual(largest?.width, 1920)
        XCTAssertEqual(largest?.height, 1440)
    }

    func testPhotoCaptureDimensionsUseCurrentActiveFormatWhenItDiffersFromRequestedMaximum() {
        // The session was configured for 1920x1440, but the active format changed later to
        // one whose supported photo dimensions top out at 1920x1080 (or 1280x720 on webcam).
        let activeAfterChange = [
            CMVideoDimensions(width: 1920, height: 1080),
            CMVideoDimensions(width: 640, height: 480)
        ]
        let dimensions = AVCameraCaptureSession.photoCaptureDimensions(
            forActiveFormatSupported: activeAfterChange
        )
        XCTAssertEqual(dimensions?.outputMax.width, 1920)
        XCTAssertEqual(dimensions?.outputMax.height, 1080)
        XCTAssertEqual(dimensions?.settingsMax.width, 1920)
        XCTAssertEqual(dimensions?.settingsMax.height, 1080)

        let webcam = AVCameraCaptureSession.photoCaptureDimensions(
            forActiveFormatSupported: [
                CMVideoDimensions(width: 1280, height: 720),
                CMVideoDimensions(width: 640, height: 480)
            ]
        )
        XCTAssertEqual(webcam?.outputMax.width, 1280)
        XCTAssertEqual(webcam?.outputMax.height, 720)
        XCTAssertEqual(webcam?.settingsMax.width, 1280)
        XCTAssertEqual(webcam?.settingsMax.height, 720)

        XCTAssertNil(AVCameraCaptureSession.photoCaptureDimensions(forActiveFormatSupported: []))
    }

    func testPhotoCaptureDimensionsRestoreLargestSizeForActiveFormat() {
        let dimensions = AVCameraCaptureSession.photoCaptureDimensions(
            forActiveFormatSupported: [
                CMVideoDimensions(width: 1920, height: 1440),
                CMVideoDimensions(width: 1920, height: 1080),
                CMVideoDimensions(width: 640, height: 480)
            ]
        )
        XCTAssertEqual(dimensions?.outputMax.width, 1920)
        XCTAssertEqual(dimensions?.outputMax.height, 1440)
        XCTAssertEqual(dimensions?.settingsMax.width, 1920)
        XCTAssertEqual(dimensions?.settingsMax.height, 1440)
    }

    func testCameraStartGuardRejectsStaleStartTokens() {
        let guardToken = CameraStartGuard()
        let first = guardToken.advance()
        XCTAssertTrue(guardToken.isCurrent(first))
        let second = guardToken.advance()
        XCTAssertFalse(guardToken.isCurrent(first))
        XCTAssertTrue(guardToken.isCurrent(second))
    }

    private func runStartup(
        isCurrent: @escaping () -> Bool = { true },
        reconfigure: @escaping () throws -> Void = {},
        lockDevice: @escaping () throws -> Void = {},
        unlockDevice: @escaping () -> Void = {},
        applyPhotoFormat: @escaping () -> Void = {},
        activeSupportedDimensions: @escaping () -> [CMVideoDimensions] = {
            [
                CMVideoDimensions(width: 1920, height: 1440),
                CMVideoDimensions(width: 1920, height: 1080)
            ]
        },
        configurePhotoOutput: @escaping (CMVideoDimensions) -> Void = { _ in },
        configureConnections: @escaping () -> Void = {},
        configureSampleBuffer: @escaping () -> Void = {},
        startRunning: @escaping () -> Bool = { true }
    ) -> CameraStartupResult {
        CameraStartupRunner.run(
            isCurrent: isCurrent,
            reconfigure: reconfigure,
            lockDevice: lockDevice,
            unlockDevice: unlockDevice,
            applyPhotoFormat: applyPhotoFormat,
            activeSupportedDimensions: activeSupportedDimensions,
            configurePhotoOutput: configurePhotoOutput,
            configureConnections: configureConnections,
            configureSampleBuffer: configureSampleBuffer,
            startRunning: startRunning
        )
    }

    func testStartupWithoutPhotoDimensionsReportsErrorAndReleasesLock() {
        var locked = 0
        var unlocked = 0
        var outputConfigured = false
        var started = false

        let result = runStartup(
            lockDevice: { locked += 1 },
            unlockDevice: { unlocked += 1 },
            activeSupportedDimensions: { [] },
            configurePhotoOutput: { _ in outputConfigured = true },
            startRunning: { started = true; return true }
        )

        XCTAssertEqual(result, .failed(.photoDimensionsUnavailable))
        XCTAssertEqual(locked, 1)
        XCTAssertEqual(unlocked, 1)
        XCTAssertFalse(outputConfigured)
        XCTAssertFalse(started)
    }

    func testStartupRunnerReleasesLockWhenCancelledOrStartFails() {
        var checks = 0
        var unlockedOnCancel = false
        let cancelled = runStartup(
            isCurrent: {
                checks += 1
                return checks <= 3
            },
            lockDevice: {},
            unlockDevice: { unlockedOnCancel = true },
            configurePhotoOutput: { _ in },
            startRunning: { XCTFail("Stale startup must not start the session"); return true }
        )
        XCTAssertEqual(cancelled, .cancelled)
        XCTAssertTrue(unlockedOnCancel)

        var unlockedOnFailure = false
        var output: CMVideoDimensions?
        let failed = runStartup(
            lockDevice: {},
            unlockDevice: { unlockedOnFailure = true },
            configurePhotoOutput: { output = $0 },
            startRunning: { false }
        )
        XCTAssertEqual(failed, .failed(.configurationFailed("The camera could not start.")))
        XCTAssertTrue(unlockedOnFailure)
        XCTAssertEqual(output?.width, 1920)
        XCTAssertEqual(output?.height, 1440)
    }

    func testPhotoFormatChoicePrefersPhotoCapableFormatOverLargerVideoOnlyFormat() {
        let videoOnly4K = AVCameraCaptureSession.photoFormatRank(
            supportedPhotoDimensions: [],
            videoDimensions: CMVideoDimensions(width: 4096, height: 2160)
        )
        let photoCapable = AVCameraCaptureSession.photoFormatRank(
            supportedPhotoDimensions: [CMVideoDimensions(width: 1920, height: 1080)],
            videoDimensions: CMVideoDimensions(width: 1280, height: 720)
        )
        XCTAssertEqual(
            AVCameraCaptureSession.preferredPhotoFormatIndex(in: [videoOnly4K, photoCapable]),
            1
        )

        let largerPhotoCapable = AVCameraCaptureSession.photoFormatRank(
            supportedPhotoDimensions: [CMVideoDimensions(width: 1920, height: 1440)],
            videoDimensions: CMVideoDimensions(width: 1280, height: 720)
        )
        XCTAssertEqual(
            AVCameraCaptureSession.preferredPhotoFormatIndex(in: [photoCapable, largerPhotoCapable]),
            1
        )

        let smallVideoOnly = AVCameraCaptureSession.photoFormatRank(
            supportedPhotoDimensions: [],
            videoDimensions: CMVideoDimensions(width: 640, height: 480)
        )
        XCTAssertEqual(
            AVCameraCaptureSession.preferredPhotoFormatIndex(in: [smallVideoOnly, videoOnly4K]),
            1
        )
        XCTAssertNil(AVCameraCaptureSession.preferredPhotoFormatIndex(in: []))
    }

    func testRealAVCaptureSessionReconfiguresRepeatedlyWhileRunning() throws {
        let session = AVCaptureSession()
        let initialVideo = AVCaptureVideoDataOutput()
        let initialPhoto = AVCapturePhotoOutput()
        try AVCameraCaptureSession.reconfigure(
            session: session,
            outputs: [initialVideo, initialPhoto]
        ) {}
        session.startRunning()
        XCTAssertTrue(session.isRunning)
        defer {
            if session.isRunning {
                session.stopRunning()
            }
        }

        for _ in 0..<4 {
            let video = AVCaptureVideoDataOutput()
            let photo = AVCapturePhotoOutput()
            try AVCameraCaptureSession.reconfigure(
                session: session,
                outputs: [video, photo]
            ) {}
            XCTAssertFalse(session.isRunning)
            session.startRunning()
            XCTAssertTrue(session.isRunning)
        }
    }
}
