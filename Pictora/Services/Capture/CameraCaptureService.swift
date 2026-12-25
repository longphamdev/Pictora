import AppKit
import AVFoundation
import Foundation

struct CameraDeviceInfo: Identifiable, Equatable {
    let id: String
    let name: String
    let isContinuityCamera: Bool
}

enum CameraCaptureError: LocalizedError, Equatable {
    case noCameraAvailable
    case captureTimedOut
    case startupTimedOut
    case captureUnavailable
    case configurationFailed(String)
    case selectedCameraDisconnected
    case sessionRuntimeError(String)
    case sessionInterrupted
    case photoDimensionsUnavailable

    var errorDescription: String? {
        switch self {
        case .noCameraAvailable:
            return "No camera is available."
        case .captureTimedOut:
            return "The camera did not return a photo in time."
        case .startupTimedOut:
            return "The camera started but did not send any video frames in time."
        case .captureUnavailable:
            return "The camera did not return image data."
        case .configurationFailed(let message):
            return message
        case .selectedCameraDisconnected:
            return "The selected camera disconnected before the photo could be captured."
        case .sessionRuntimeError(let message):
            return "The camera stopped working: \(message)"
        case .sessionInterrupted:
            return "The camera was interrupted before the photo could be captured."
        case .photoDimensionsUnavailable:
            return "The active camera format does not support photo capture."
        }
    }
}

@MainActor
protocol CameraCaptureSessionDelegate: AnyObject {
    func cameraSession(_ session: CameraCaptureSession, didUpdateDevices devices: [CameraDeviceInfo])
    func cameraSession(_ session: CameraCaptureSession, didSetFramesFlowing isFlowing: Bool)
    func cameraSession(_ session: CameraCaptureSession, didCapturePhoto data: Data)
    func cameraSession(_ session: CameraCaptureSession, didFail error: Error)
}

@MainActor
protocol CameraCaptureSession: AnyObject {
    var delegate: CameraCaptureSessionDelegate? { get set }
    var previewView: NSView { get }
    func start()
    func stop()
    func selectDevice(id: String)
    func capturePhoto()
}

struct CameraPhotoCaptureDimensions: Equatable {
    let outputMax: CMVideoDimensions
    let settingsMax: CMVideoDimensions

    static func == (lhs: CameraPhotoCaptureDimensions, rhs: CameraPhotoCaptureDimensions) -> Bool {
        lhs.outputMax.width == rhs.outputMax.width &&
            lhs.outputMax.height == rhs.outputMax.height &&
            lhs.settingsMax.width == rhs.settingsMax.width &&
            lhs.settingsMax.height == rhs.settingsMax.height
    }
}

final class CameraStartGuard {
    private let lock = NSLock()
    private var generation = 0

    func advance() -> Int {
        lock.lock()
        defer { lock.unlock() }
        generation += 1
        return generation
    }

    func isCurrent(_ generation: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return self.generation == generation
    }
}

struct CameraPhotoFormatRank: Equatable {
    let supportsPhotos: Bool
    let photoArea: Int
    let videoArea: Int
}

enum CameraStartupResult: Equatable {
    case started
    case cancelled
    case failed(CameraCaptureError)
}

enum CameraStartupRunner {
    static func run(
        isCurrent: () -> Bool,
        reconfigure: () throws -> Void,
        lockDevice: () throws -> Void,
        unlockDevice: () -> Void,
        applyPhotoFormat: () -> Void,
        activeSupportedDimensions: () -> [CMVideoDimensions],
        configurePhotoOutput: (CMVideoDimensions) -> Void,
        configureConnections: () -> Void,
        configureSampleBuffer: () -> Void,
        startRunning: () -> Bool
    ) -> CameraStartupResult {
        guard isCurrent() else { return .cancelled }
        do {
            try reconfigure()
            guard isCurrent() else { return .cancelled }
            do {
                try lockDevice()
                defer { unlockDevice() }
                guard isCurrent() else { return .cancelled }

                applyPhotoFormat()
                guard let dimensions = AVCameraCaptureSession.photoCaptureDimensions(
                    forActiveFormatSupported: activeSupportedDimensions()
                ) else {
                    return .failed(.photoDimensionsUnavailable)
                }
                configurePhotoOutput(dimensions.outputMax)

                guard isCurrent() else { return .cancelled }
                configureConnections()
                configureSampleBuffer()
                return startRunning() ? .started : .failed(.configurationFailed("The camera could not start."))
            } catch let error as CameraCaptureError {
                return .failed(error)
            } catch {
                return .failed(.configurationFailed(error.localizedDescription))
            }
        } catch let error as CameraCaptureError {
            return .failed(error)
        } catch {
            return .failed(.configurationFailed(error.localizedDescription))
        }
    }
}

private enum CameraConnectionConfigurator {
    static func configure(previewLayer: AVCaptureVideoPreviewLayer, photoOutput: AVCapturePhotoOutput) {
        if let previewConnection = previewLayer.connection,
           previewConnection.isVideoMirroringSupported {
            previewConnection.automaticallyAdjustsVideoMirroring = false
            previewConnection.isVideoMirrored = true
        }
        if let photoConnection = photoOutput.connection(with: .video),
           photoConnection.isVideoMirroringSupported {
            photoConnection.automaticallyAdjustsVideoMirroring = false
            photoConnection.isVideoMirrored = false
        }
    }
}

final class CameraPreviewView: NSView {
    let previewLayer: AVCaptureVideoPreviewLayer

    init(session: AVCaptureSession) {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        previewLayer.videoGravity = .resizeAspectFill
        wantsLayer = true
        layer = previewLayer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
    }
}

private final class FrameStreamDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let lock = NSLock()
    private var deliveredFirstFrame = false
    private let onFirstFrame: () -> Void

    init(onFirstFrame: @escaping () -> Void) {
        self.onFirstFrame = onFirstFrame
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        lock.lock()
        let shouldNotify = !deliveredFirstFrame
        deliveredFirstFrame = true
        lock.unlock()
        guard shouldNotify else { return }
        onFirstFrame()
    }
}

private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let completion: (Result<Data, Error>) -> Void

    init(completion: @escaping (Result<Data, Error>) -> Void) {
        self.completion = completion
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        if let error {
            completion(.failure(error))
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            completion(.failure(CameraCaptureError.captureUnavailable))
            return
        }
        completion(.success(data))
    }
}

@MainActor
final class AVCameraCaptureSession: NSObject, CameraCaptureSession {
    weak var delegate: CameraCaptureSessionDelegate?
    let previewView: NSView

    private let captureSession = AVCaptureSession()
    private let previewLayerView: CameraPreviewView
    private let videoOutput = AVCaptureVideoDataOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "Pictora.CameraSession", qos: .userInitiated)
    private let videoQueue = DispatchQueue(label: "Pictora.CameraFrames", qos: .userInitiated)
    private let discoverySession: AVCaptureDevice.DiscoverySession
    private let startGuard = CameraStartGuard()

    private var deviceObservers: [NSObjectProtocol] = []
    private var devices: [CameraDeviceInfo] = []
    private var isStarted = false
    private var selectedDeviceID: String?
    private var configuredDeviceID: String?
    private var configuredDevice: AVCaptureDevice?
    private var frameToken = 0
    private var currentFrameDelegate: FrameStreamDelegate?
    private var pendingPhotoDelegate: PhotoCaptureDelegate?

    override init() {
        let types: [AVCaptureDevice.DeviceType] = [
            .continuityCamera,
            .builtInWideAngleCamera,
            .external
        ]
        discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: types,
            mediaType: .video,
            position: .unspecified
        )
        previewLayerView = CameraPreviewView(session: captureSession)
        previewView = previewLayerView
        super.init()
        videoOutput.alwaysDiscardsLateVideoFrames = true
    }

    // Apply a session configuration in the order required by AVFoundation: stopRunning must
    // happen before beginConfiguration, never between beginConfiguration and commitConfiguration.
    static func reconfigure(
        session: AVCaptureSession,
        outputs: [AVCaptureOutput],
        configure: () throws -> Void
    ) throws {
        if session.isRunning {
            session.stopRunning()
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        for input in session.inputs {
            session.removeInput(input)
        }
        for output in session.outputs {
            session.removeOutput(output)
        }
        for output in outputs {
            guard session.canAddOutput(output) else {
                throw CameraCaptureError.configurationFailed("The selected camera could not be configured.")
            }
            session.addOutput(output)
        }
        try configure()
    }

    nonisolated static func largestPhotoDimensions(in dimensions: [CMVideoDimensions]) -> CMVideoDimensions? {
        dimensions.max { lhs, rhs in
            photoArea(of: lhs) < photoArea(of: rhs)
        }
    }

    nonisolated static func photoCaptureDimensions(
        forActiveFormatSupported supportedDimensions: [CMVideoDimensions]
    ) -> CameraPhotoCaptureDimensions? {
        guard let largest = largestPhotoDimensions(in: supportedDimensions) else { return nil }
        return CameraPhotoCaptureDimensions(outputMax: largest, settingsMax: largest)
    }

    nonisolated static func photoFormatRank(
        supportedPhotoDimensions: [CMVideoDimensions],
        videoDimensions: CMVideoDimensions
    ) -> CameraPhotoFormatRank {
        let supportedArea = largestPhotoDimensions(in: supportedPhotoDimensions).map { photoArea(of: $0) } ?? 0
        return CameraPhotoFormatRank(
            supportsPhotos: supportedArea > 0,
            photoArea: supportedArea,
            videoArea: photoArea(of: videoDimensions)
        )
    }

    nonisolated static func preferredPhotoFormatIndex(in ranks: [CameraPhotoFormatRank]) -> Int? {
        ranks.indices.max { lhs, rhs in
            isRankedBelow(ranks[lhs], ranks[rhs])
        }
    }

    nonisolated private static func isRankedBelow(_ lhs: CameraPhotoFormatRank, _ rhs: CameraPhotoFormatRank) -> Bool {
        if lhs.supportsPhotos != rhs.supportsPhotos {
            return rhs.supportsPhotos
        }
        if lhs.supportsPhotos {
            return lhs.photoArea < rhs.photoArea
        }
        return lhs.videoArea < rhs.videoArea
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        let center = NotificationCenter.default
        let connect = center.addObserver(
            forName: AVCaptureDevice.wasConnectedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshDevices()
            }
        }
        let disconnect = center.addObserver(
            forName: AVCaptureDevice.wasDisconnectedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshDevices()
            }
        }
        let runtimeError = center.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification,
            object: captureSession,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                guard let self, self.isStarted else { return }
                let error = notification.userInfo?[AVCaptureSessionErrorKey] as? NSError
                let message = error?.localizedDescription ?? "The camera session stopped unexpectedly."
                self.delegate?.cameraSession(self, didFail: CameraCaptureError.sessionRuntimeError(message))
            }
        }
        let interrupted = center.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification,
            object: captureSession,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isStarted else { return }
                self.delegate?.cameraSession(self, didFail: CameraCaptureError.sessionInterrupted)
            }
        }
        deviceObservers = [connect, disconnect, runtimeError, interrupted]
        refreshDevices()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        selectedDeviceID = nil
        configuredDeviceID = nil
        configuredDevice = nil
        frameToken = startGuard.advance()
        pendingPhotoDelegate = nil
        currentFrameDelegate = nil

        for observer in deviceObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        deviceObservers.removeAll()
        delegate?.cameraSession(self, didSetFramesFlowing: false)
        stopAndClearSession()
    }

    func selectDevice(id: String) {
        guard isStarted else { return }
        guard let device = discoverySession.devices.first(where: { $0.uniqueID == id }) else {
            delegate?.cameraSession(self, didFail: CameraCaptureError.noCameraAvailable)
            return
        }
        if selectedDeviceID == id && configuredDeviceID == id {
            return
        }

        selectedDeviceID = id
        configuredDeviceID = id
        configuredDevice = device
        frameToken = startGuard.advance()
        pendingPhotoDelegate = nil
        currentFrameDelegate = nil
        delegate?.cameraSession(self, didSetFramesFlowing: false)
        configureAndStart(device: device, token: frameToken)
    }

    func capturePhoto() {
        guard isStarted,
              let selectedDeviceID,
              configuredDeviceID == selectedDeviceID,
              let device = configuredDevice else {
            delegate?.cameraSession(self, didFail: CameraCaptureError.noCameraAvailable)
            return
        }

        let token = frameToken
        let photoDelegate = PhotoCaptureDelegate { [weak self] result in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isStarted, self.frameToken == token else { return }
                self.pendingPhotoDelegate = nil
                switch result {
                case .success(let data):
                    self.delegate?.cameraSession(self, didCapturePhoto: data)
                case .failure(let error):
                    self.delegate?.cameraSession(self, didFail: error)
                }
            }
        }
        pendingPhotoDelegate = photoDelegate

        // Every change to the session, device and photo output happens on sessionQueue.
        let photoOutput = self.photoOutput
        let startGuard = self.startGuard
        sessionQueue.async { [weak self] in
            guard startGuard.isCurrent(token) else { return }
            // Always derive the request from the format active right now. The system or
            // another app may have changed the active format since this session was configured,
            // and capturePhoto throws if the settings dimensions are unsupported.
            guard let dimensions = Self.photoCaptureDimensions(
                forActiveFormatSupported: device.activeFormat.supportedMaxPhotoDimensions
            ) else {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.isStarted, self.frameToken == token else { return }
                    self.pendingPhotoDelegate = nil
                    self.delegate?.cameraSession(self, didFail: CameraCaptureError.photoDimensionsUnavailable)
                }
                return
            }
            if photoOutput.maxPhotoDimensions.width != dimensions.outputMax.width ||
                photoOutput.maxPhotoDimensions.height != dimensions.outputMax.height {
                photoOutput.maxPhotoDimensions = dimensions.outputMax
            }

            let settings = AVCapturePhotoSettings()
            settings.photoQualityPrioritization = .quality
            settings.maxPhotoDimensions = dimensions.settingsMax
            photoOutput.capturePhoto(with: settings, delegate: photoDelegate)
        }
    }

    private func refreshDevices() {
        guard isStarted else { return }
        let updated = discoverySession.devices.map { device in
            CameraDeviceInfo(
                id: device.uniqueID,
                name: device.localizedName,
                isContinuityCamera: device.isContinuityCamera
            )
        }
        devices = updated

        if let selectedDeviceID, !updated.contains(where: { $0.id == selectedDeviceID }) {
            self.selectedDeviceID = nil
            configuredDeviceID = nil
            configuredDevice = nil
            frameToken = startGuard.advance()
            pendingPhotoDelegate = nil
            currentFrameDelegate = nil
            stopAndClearSession()
            delegate?.cameraSession(self, didSetFramesFlowing: false)
        }

        delegate?.cameraSession(self, didUpdateDevices: updated)
    }

    private func configureAndStart(device: AVCaptureDevice, token: Int) {
        let frameDelegate = FrameStreamDelegate { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isStarted, self.frameToken == token else { return }
                self.delegate?.cameraSession(self, didSetFramesFlowing: true)
            }
        }
        currentFrameDelegate = frameDelegate

        let session = captureSession
        let videoOutput = self.videoOutput
        let photoOutput = self.photoOutput
        let videoQueue = self.videoQueue
        let previewLayer = previewLayerView.previewLayer
        let startGuard = self.startGuard
        sessionQueue.async { [weak self] in
            let result = CameraStartupRunner.run(
                isCurrent: { startGuard.isCurrent(token) },
                reconfigure: {
                    try Self.reconfigure(session: session, outputs: [videoOutput, photoOutput]) {
                        let input = try AVCaptureDeviceInput(device: device)
                        guard session.canAddInput(input) else {
                            throw CameraCaptureError.configurationFailed("The selected camera could not be added.")
                        }
                        session.addInput(input)
                        if session.canSetSessionPreset(.photo) {
                            session.sessionPreset = .photo
                        }
                        photoOutput.maxPhotoQualityPrioritization = .quality
                    }
                },
                lockDevice: {
                    try device.lockForConfiguration()
                },
                unlockDevice: {
                    device.unlockForConfiguration()
                },
                applyPhotoFormat: {
                    let ranks = device.formats.map { format in
                        Self.photoFormatRank(
                            supportedPhotoDimensions: format.supportedMaxPhotoDimensions,
                            videoDimensions: CMVideoFormatDescriptionGetDimensions(format.formatDescription)
                        )
                    }
                    if let index = Self.preferredPhotoFormatIndex(in: ranks) {
                        device.activeFormat = device.formats[index]
                    }
                },
                activeSupportedDimensions: {
                    device.activeFormat.supportedMaxPhotoDimensions
                },
                configurePhotoOutput: { maxDimensions in
                    photoOutput.maxPhotoDimensions = maxDimensions
                },
                configureConnections: {
                    CameraConnectionConfigurator.configure(previewLayer: previewLayer, photoOutput: photoOutput)
                },
                configureSampleBuffer: {
                    videoOutput.setSampleBufferDelegate(frameDelegate, queue: videoQueue)
                },
                startRunning: {
                    session.startRunning()
                    if session.isRunning {
                        CameraConnectionConfigurator.configure(previewLayer: previewLayer, photoOutput: photoOutput)
                    }
                    return session.isRunning
                }
            )

            guard case .failed(let failure) = result else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isStarted, self.frameToken == token else { return }
                self.configuredDeviceID = nil
                self.configuredDevice = nil
                self.delegate?.cameraSession(self, didFail: failure)
            }
        }
    }

    private func stopAndClearSession() {
        let session = captureSession
        sessionQueue.async {
            if session.isRunning {
                session.stopRunning()
            }
            session.beginConfiguration()
            for input in session.inputs {
                session.removeInput(input)
            }
            for output in session.outputs {
                session.removeOutput(output)
            }
            session.commitConfiguration()
        }
    }

    nonisolated private static func photoArea(of dimensions: CMVideoDimensions) -> Int {
        Int(dimensions.width) * Int(dimensions.height)
    }
}
