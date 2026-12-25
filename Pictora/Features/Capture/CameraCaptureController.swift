import AppKit
import Combine
import Foundation

enum CameraCapturePermissionState: Equatable {
    case notDetermined
    case requesting
    case authorized
    case denied
    case restricted
}

enum CameraCaptureOutcome {
    case cancelled
    case photo(Data)
    case failure(Error)
}

@MainActor
protocol CameraCaptureScheduledTask {
    func cancel()
}

@MainActor
protocol CameraCaptureTimeoutScheduling {
    func scheduleTimeout(after delay: TimeInterval, handler: @escaping @MainActor () -> Void) -> CameraCaptureScheduledTask
}

@MainActor
final class DispatchCameraCaptureScheduler: CameraCaptureTimeoutScheduling {
    private final class WorkItemTask: CameraCaptureScheduledTask {
        private let workItem: DispatchWorkItem

        init(workItem: DispatchWorkItem) {
            self.workItem = workItem
        }

        func cancel() {
            workItem.cancel()
        }
    }

    func scheduleTimeout(after delay: TimeInterval, handler: @escaping @MainActor () -> Void) -> CameraCaptureScheduledTask {
        let workItem = DispatchWorkItem {
            Task { @MainActor in
                handler()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
        return WorkItemTask(workItem: workItem)
    }
}

@MainActor
final class CameraCaptureController: ObservableObject {
    static let startupTimeout: TimeInterval = 15
    static let captureTimeout: TimeInterval = 10

    @Published private(set) var permissionState: CameraCapturePermissionState = .notDetermined
    @Published private(set) var devices: [CameraDeviceInfo] = []
    @Published private(set) var selectedDeviceID: String?
    @Published private(set) var isFramesFlowing = false
    @Published private(set) var isCapturing = false
    @Published private(set) var errorMessage: String?

    let session: CameraCaptureSession
    let permissionService: CameraPermissionProviding
    let preferences: AppPreferences
    let scheduler: CameraCaptureTimeoutScheduling
    var onFinish: ((CameraCaptureOutcome) -> Void)?

    private var isActive = false
    private var isFinished = false
    private var isSessionStarted = false
    private var timeoutToken: CameraCaptureScheduledTask?
    private var startupTimeoutToken: CameraCaptureScheduledTask?

    init(
        session: CameraCaptureSession,
        permissionService: CameraPermissionProviding,
        preferences: AppPreferences,
        scheduler: CameraCaptureTimeoutScheduling
    ) {
        self.session = session
        self.permissionService = permissionService
        self.preferences = preferences
        self.scheduler = scheduler
    }

    var previewView: NSView {
        session.previewView
    }

    var canCapture: Bool {
        isActive
            && !isFinished
            && permissionState == .authorized
            && selectedDeviceID != nil
            && isFramesFlowing
            && !isCapturing
            && errorMessage == nil
    }

    var statusMessage: String? {
        switch permissionState {
        case .notDetermined:
            return "Camera access is required to take a photo."
        case .requesting:
            return "Waiting for camera permission…"
        case .denied:
            return "Camera access is denied. Allow Pictora in System Settings to take a photo."
        case .restricted:
            return "Camera access is restricted on this Mac."
        case .authorized:
            if let errorMessage {
                return errorMessage
            }
            if devices.isEmpty {
                return "No cameras are available."
            }
            if selectedDeviceID == nil {
                return "Choose a camera."
            }
            if isCapturing {
                return "Taking photo…"
            }
            if !isFramesFlowing {
                return "Starting camera…"
            }
            return nil
        }
    }

    func start() {
        guard !isActive else { return }
        isActive = true
        isFinished = false
        isSessionStarted = false
        devices = []
        selectedDeviceID = nil
        isFramesFlowing = false
        isCapturing = false
        errorMessage = nil
        timeoutToken?.cancel()
        timeoutToken = nil
        startupTimeoutToken?.cancel()
        startupTimeoutToken = nil
        permissionState = Self.permissionState(from: permissionService.currentStatus())

        switch permissionState {
        case .authorized:
            beginSession()
        case .notDetermined:
            requestPermission()
        case .denied, .restricted, .requesting:
            break
        }
    }

    func cancel() {
        guard isActive, !isFinished else { return }
        finish(.cancelled)
    }

    func openSystemSettings() {
        permissionService.openSystemSettings()
    }

    func checkPermissionAgain() {
        guard isActive, !isFinished, permissionState == .denied || permissionState == .restricted else {
            return
        }
        let status = permissionService.currentStatus()
        switch status {
        case .authorized:
            permissionState = .authorized
            errorMessage = nil
            beginSession()
        case .notDetermined:
            permissionState = .notDetermined
            requestPermission()
        case .denied:
            permissionState = .denied
        case .restricted:
            permissionState = .restricted
        }
    }

    func selectDevice(id: String) {
        guard isActive, !isFinished, permissionState == .authorized, !isCapturing else { return }
        guard devices.contains(where: { $0.id == id }) else { return }
        if isSessionStarted, selectedDeviceID == id, errorMessage == nil {
            return
        }
        errorMessage = nil
        preferences.lastUsedCameraID = id
        if !isSessionStarted {
            beginSession()
        }
        guard devices.contains(where: { $0.id == id }) else { return }
        if selectedDeviceID != id {
            applySelection(id)
            session.selectDevice(id: id)
        }
    }

    func capture() {
        guard canCapture else { return }
        isCapturing = true
        timeoutToken?.cancel()
        timeoutToken = scheduler.scheduleTimeout(after: Self.captureTimeout) { [weak self] in
            self?.handleTimeout()
        }
        session.capturePhoto()
    }

    private func requestPermission() {
        permissionState = .requesting
        permissionService.requestAccess { [weak self] granted in
            guard let self, self.isActive, !self.isFinished, self.permissionState == .requesting else { return }
            if granted {
                self.permissionState = .authorized
                self.beginSession()
            } else {
                let status = self.permissionService.currentStatus()
                self.permissionState = status == .restricted ? .restricted : .denied
            }
        }
    }

    private func beginSession() {
        guard isActive, !isFinished, permissionState == .authorized, !isSessionStarted else { return }
        isSessionStarted = true
        session.delegate = self
        session.start()
    }

    private func applySelection(_ id: String?) {
        selectedDeviceID = id
        isFramesFlowing = false
        if id != nil {
            scheduleStartupTimeout()
        } else {
            cancelStartupTimeout()
        }
    }

    private func scheduleStartupTimeout() {
        startupTimeoutToken?.cancel()
        startupTimeoutToken = scheduler.scheduleTimeout(after: Self.startupTimeout) { [weak self] in
            self?.handleStartupTimeout()
        }
    }

    private func cancelStartupTimeout() {
        startupTimeoutToken?.cancel()
        startupTimeoutToken = nil
    }

    private func preferredDeviceID(from devices: [CameraDeviceInfo]) -> String? {
        if let lastUsed = preferences.lastUsedCameraID,
           devices.contains(where: { $0.id == lastUsed }) {
            return lastUsed
        }
        if let continuityCamera = devices.first(where: { $0.isContinuityCamera }) {
            return continuityCamera.id
        }
        return devices.first?.id
    }

    private func handleDevicesUpdated(_ devices: [CameraDeviceInfo]) {
        guard isActive, !isFinished else { return }
        self.devices = devices
        if isCapturing {
            if let selectedDeviceID, !devices.contains(where: { $0.id == selectedDeviceID }) {
                finish(.failure(CameraCaptureError.selectedCameraDisconnected))
            }
            return
        }
        let preferred = preferredDeviceID(from: devices)
        if let selectedDeviceID, selectedDeviceID == preferred,
           devices.contains(where: { $0.id == selectedDeviceID }) {
            return
        }
        applySelection(preferred)
        if let preferred {
            session.selectDevice(id: preferred)
        }
    }

    private func handleFramesFlowing(_ flowing: Bool) {
        guard isActive, !isFinished, permissionState == .authorized else { return }
        isFramesFlowing = flowing
        if flowing {
            cancelStartupTimeout()
        }
    }

    private func handlePhoto(_ data: Data) {
        guard isActive, !isFinished, isCapturing else { return }
        timeoutToken?.cancel()
        timeoutToken = nil
        isCapturing = false
        if let selectedDeviceID {
            preferences.lastUsedCameraID = selectedDeviceID
        }
        finish(.photo(data))
    }

    private func handleFailure(_ error: Error) {
        guard isActive, !isFinished else { return }
        timeoutToken?.cancel()
        timeoutToken = nil
        cancelStartupTimeout()
        if isCapturing {
            isCapturing = false
            finish(.failure(error))
            return
        }
        isCapturing = false
        errorMessage = error.localizedDescription
        applySelection(nil)
        releaseSession()
    }

    private func handleTimeout() {
        guard isActive, !isFinished, isCapturing else { return }
        timeoutToken = nil
        isCapturing = false
        finish(.failure(CameraCaptureError.captureTimedOut))
    }

    private func handleStartupTimeout() {
        guard isActive,
              !isFinished,
              permissionState == .authorized,
              !isCapturing,
              selectedDeviceID != nil,
              !isFramesFlowing else { return }
        startupTimeoutToken = nil
        handleFailure(CameraCaptureError.startupTimedOut)
    }

    private func finish(_ outcome: CameraCaptureOutcome) {
        guard !isFinished else { return }
        isFinished = true
        isActive = false
        timeoutToken?.cancel()
        timeoutToken = nil
        startupTimeoutToken?.cancel()
        startupTimeoutToken = nil
        isCapturing = false
        isFramesFlowing = false
        releaseSession()
        onFinish?(outcome)
    }

    private func releaseSession() {
        session.delegate = nil
        guard isSessionStarted else { return }
        isSessionStarted = false
        session.stop()
    }

    private static func permissionState(from status: CameraAuthorizationStatus) -> CameraCapturePermissionState {
        switch status {
        case .notDetermined:
            return .notDetermined
        case .authorized:
            return .authorized
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        }
    }
}

extension CameraCaptureController: CameraCaptureSessionDelegate {
    func cameraSession(_ session: CameraCaptureSession, didUpdateDevices devices: [CameraDeviceInfo]) {
        handleDevicesUpdated(devices)
    }

    func cameraSession(_ session: CameraCaptureSession, didSetFramesFlowing isFlowing: Bool) {
        handleFramesFlowing(isFlowing)
    }

    func cameraSession(_ session: CameraCaptureSession, didCapturePhoto data: Data) {
        handlePhoto(data)
    }

    func cameraSession(_ session: CameraCaptureSession, didFail error: Error) {
        handleFailure(error)
    }
}
