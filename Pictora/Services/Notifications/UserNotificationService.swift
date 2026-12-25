import AppKit
import Foundation
import UserNotifications

protocol CaptureNotificationSending {
    func notifyCaptureSaved(localPath: String)
    func notifyUploadSuccess(fileName: String, remotePath: String)
    func notifyUploadFailure(fileName: String, errorMessage: String)
}

final class UserNotificationService: NSObject, UNUserNotificationCenterDelegate, CaptureNotificationSending {
    override init() {
        super.init()

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        requestAuthorization()
    }

    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func requestAuthorizationOrOpenSettings() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                self.requestAuthorization()
            case .authorized, .denied, .provisional, .ephemeral:
                self.openSystemNotificationSettings()
            @unknown default:
                self.openSystemNotificationSettings()
            }
        }
    }

    private func openSystemNotificationSettings() {
        DispatchQueue.main.async {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func notifyCaptureSaved(localPath: String) {
        let content = UNMutableNotificationContent()
        content.title = "Capture saved"
        content.body = localPath
        content.sound = .default
        deliver(content)
    }

    func notifyUploadSuccess(fileName: String, remotePath: String) {
        let content = UNMutableNotificationContent()
        content.title = "Upload complete"
        content.body = "\(fileName) uploaded to \(remotePath)"
        content.sound = .default
        deliver(content)
    }

    func notifyUploadFailure(fileName: String, errorMessage: String) {
        let content = UNMutableNotificationContent()
        content.title = "Upload failed"
        content.body = "\(fileName): \(errorMessage)"
        content.sound = .default
        deliver(content)
    }

    func notifyTestMessage() {
        let content = UNMutableNotificationContent()
        content.title = "Pictora notification test"
        content.body = "Notifications are working."
        content.sound = .default
        deliver(content)
    }

    private func deliver(_ content: UNMutableNotificationContent) {
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
