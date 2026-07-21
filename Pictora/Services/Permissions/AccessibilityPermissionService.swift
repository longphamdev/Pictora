import AppKit
import ApplicationServices
import Foundation

@MainActor
protocol AccessibilityPermissionServicing: AnyObject {
    func currentStatus() -> AccessibilityPermissionService.Status
    func requestAccess() -> Bool
    func openSystemSettings()
}

@MainActor
final class AccessibilityPermissionService: AccessibilityPermissionServicing {
    enum Status: Equatable {
        case granted
        case denied
    }

    func currentStatus() -> Status {
        AXIsProcessTrusted() ? .granted : .denied
    }

    func requestAccess() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
