import AppKit
import AVFoundation
import Foundation

enum CameraAuthorizationStatus: Equatable {
    case notDetermined
    case authorized
    case denied
    case restricted
}

@MainActor
protocol CameraPermissionProviding {
    func currentStatus() -> CameraAuthorizationStatus
    func requestAccess(_ completion: @escaping @MainActor (Bool) -> Void)
    func openSystemSettings()
}

@MainActor
final class CameraPermissionService: CameraPermissionProviding {
    func currentStatus() -> CameraAuthorizationStatus {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            return .notDetermined
        case .authorized:
            return .authorized
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .denied
        }
    }

    func requestAccess(_ completion: @escaping @MainActor (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            Task { @MainActor in
                completion(granted)
            }
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
