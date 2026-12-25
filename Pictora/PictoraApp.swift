import AppKit
import SwiftUI

@main
struct PictoraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsRootView(appDelegate: appDelegate)
        }
    }
}

struct SettingsRootView: View {
    let appDelegate: AppDelegate

    var body: some View {
        if let appState = appDelegate.appState {
            SettingsView(
                preferences: appState.preferences,
                autoTypeController: appState.autoTypeController,
                historyStore: appState.historyStore,
                annotationCoordinator: appState.annotationCoordinator,
                shortcutRegistrationState: appState.shortcutRegistrationState,
                onShortcutChange: { appState.updateKeyboardShortcut($0, to: $1) },
                onLaunchAtLoginChange: { appState.updateLaunchAtLogin($0) },
                onOpenAnnotation: { appState.showAnnotationEditor() }
            )
        } else {
            ProgressView()
                .frame(width: 320, height: 120)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    fileprivate var appState: AppState?

    private var wasLaunchedAtLogin: Bool {
        let userInfo = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)
        return userInfo?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            return
        }

        let configStore = AppConfigStore()
        let preferences = AppPreferences(configStore: configStore)
        let historyStore = CaptureHistoryStore()
        let clipboardService = ClipboardService()
        let storageService = LocalStorageService()
        let ocrService = TextRecognitionService()
        let rcloneValidator = RcloneConfigValidator()
        let uploadService = RcloneUploadService(validator: rcloneValidator)
        let notificationService = UserNotificationService()
        let autoTypeController = AutoTypeController(clipboardService: clipboardService)
        let captureService = ScreenCaptureService()
        let photoDecoder = PhotoDecoder()
        let captureCoordinator = CaptureCoordinator(
            preferences: preferences,
            historyStore: historyStore,
            captureService: captureService,
            storageService: storageService,
            ocrService: ocrService,
            clipboardService: clipboardService,
            uploadService: uploadService,
            notificationService: notificationService
        )
        let cameraPresenter = CameraCaptureWindowController(
            preferences: preferences,
            permissionService: CameraPermissionService(),
            session: AVCameraCaptureSession(),
            scheduler: DispatchCameraCaptureScheduler(),
            onPhotoCaptured: { [weak captureCoordinator] data in
                guard let captureCoordinator else { return }
                Task { @MainActor in
                    await captureCoordinator.capturePhoto(data: data, decoder: photoDecoder)
                }
            },
            onCaptureFailed: { [weak captureCoordinator] error in
                guard let captureCoordinator else { return }
                Task { @MainActor in
                    await captureCoordinator.capturePhotoFailed(error: error)
                }
            }
        )
        let annotationExportService = AnnotationExportService(
            clipboardService: clipboardService
        )
        let annotationCoordinator = AnnotationCoordinator(
            historyStore: historyStore,
            exportService: annotationExportService
        )

        appState = AppState(
            preferences: preferences,
            historyStore: historyStore,
            captureCoordinator: captureCoordinator,
            annotationCoordinator: annotationCoordinator,
            autoTypeController: autoTypeController,
            launchedAtLogin: wasLaunchedAtLogin,
            cameraPresenter: cameraPresenter
        )
        appState?.configure()
        NSApp.setActivationPolicy(.accessory)
        appState?.presentConfigLoadIssueIfNeeded()
        appState?.handleLaunch()
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.shutdownCameraCapture()
        appState?.stopAutoType()
    }
}
