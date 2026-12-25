import AppKit
import CoreGraphics
import Foundation

protocol ScreenRecordingPermissionProviding {
    func currentStatus() -> ScreenRecordingPermissionService.Status
    func requestAccess() -> Bool
    func openSystemSettings()
}

@MainActor
final class ScreenRecordingPermissionService: ScreenRecordingPermissionProviding {
    enum Status {
        case granted
        case denied
    }

    func currentStatus() -> Status {
        CGPreflightScreenCaptureAccess() ? .granted : .denied
    }

    func requestAccess() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
