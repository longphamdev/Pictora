import AppKit
import CoreGraphics
import Foundation

@MainActor
final class ScreenRecordingPermissionService {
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
