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
    case captureUnavailable
    case configurationFailed(String)
    case selectedCameraDisconnected
    case sessionRuntimeError(String)
    case sessionInterrupted

    var errorDescription: String? {
        switch self {
        case .noCameraAvailable:
            return "No camera is available."
        case .captureTimedOut:
            return "The camera did not return a photo in time."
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

private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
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

    private var deviceObservers: [NSObjectProtocol] = []
    private var devices: [CameraDeviceInfo] = []
    private var isStarted = false
    private var selectedDeviceID: String?
    private var configuredDeviceID: String?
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

    static func largestPhotoDimensions(in dimensions: [CMVideoDimensions]) -> CMVideoDimensions? {
        dimensions.max { lhs, rhs in
            photoArea(of: lhs) < photoArea(of: rhs)
        }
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
        frameToken += 1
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
        frameToken += 1
        pendingPhotoDelegate = nil
        currentFrameDelegate = nil
        delegate?.cameraSession(self, didSetFramesFlowing: false)
        configureAndStart(device: device, token: frameToken)
    }

    func capturePhoto() {
        guard isStarted,
              selectedDeviceID != nil,
              configuredDeviceID == selectedDeviceID else {
            delegate?.cameraSession(self, didFail: CameraCaptureError.noCameraAvailable)
            return
        }

        let settings = AVCapturePhotoSettings()
        settings.photoQualityPrioritization = .quality
        let maxPhotoDimensions = photoOutput.maxPhotoDimensions
        if maxPhotoDimensions.width > 0 && maxPhotoDimensions.height > 0 {
            settings.maxPhotoDimensions = maxPhotoDimensions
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
        photoOutput.capturePhoto(with: settings, delegate: photoDelegate)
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
            frameToken += 1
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
                self.configureConnections()
                self.delegate?.cameraSession(self, didSetFramesFlowing: true)
            }
        }
        currentFrameDelegate = frameDelegate

        let session = captureSession
        let videoOutput = self.videoOutput
        let photoOutput = self.photoOutput
        let videoQueue = self.videoQueue
        sessionQueue.async { [weak self] in
            var failure: CameraCaptureError?

            do {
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
                // Select the format with the largest supported photo dimensions after the
                // preset is committed so the preset cannot overwrite the explicit choice.
                do {
                    try device.lockForConfiguration()
                    defer { device.unlockForConfiguration() }
                    if let largestFormat = device.formats.max(by: {
                        Self.photoArea(of: $0) < Self.photoArea(of: $1)
                    }) {
                        device.activeFormat = largestFormat
                    }
                } catch {
                    // Keep the device's current format when selecting its largest format fails.
                }
                let supportedDimensions = device.activeFormat.supportedMaxPhotoDimensions
                if let largestDimensions = Self.largestPhotoDimensions(in: supportedDimensions) {
                    // Both the output and each photo request must ask for the maximum dimensions;
                    // otherwise AVFoundation returns the default (smaller) photo size.
                    photoOutput.maxPhotoDimensions = largestDimensions
                }
            } catch let error as CameraCaptureError {
                failure = error
            } catch {
                failure = CameraCaptureError.configurationFailed(error.localizedDescription)
            }

            let configurationFailure = failure

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard self.isStarted, self.frameToken == token else {
                    self.sessionQueue.async {
                        if session.isRunning {
                            session.stopRunning()
                        }
                    }
                    return
                }
                if let configurationFailure {
                    self.configuredDeviceID = nil
                    self.delegate?.cameraSession(self, didFail: configurationFailure)
                    return
                }
                self.configureConnections()
                videoOutput.setSampleBufferDelegate(frameDelegate, queue: videoQueue)
                self.sessionQueue.async {
                    if !session.isRunning {
                        session.startRunning()
                    }
                }
            }
        }
    }

    private func configureConnections() {
        if let previewConnection = previewLayerView.previewLayer.connection,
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

    private static func photoArea(of format: AVCaptureDevice.Format) -> Int {
        if let largest = largestPhotoDimensions(in: format.supportedMaxPhotoDimensions) {
            return photoArea(of: largest)
        }
        return photoArea(of: CMVideoFormatDescriptionGetDimensions(format.formatDescription))
    }

    private static func photoArea(of dimensions: CMVideoDimensions) -> Int {
        Int(dimensions.width) * Int(dimensions.height)
    }
}
