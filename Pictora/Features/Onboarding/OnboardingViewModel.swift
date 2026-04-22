import Foundation

@MainActor
final class OnboardingViewModel: ObservableObject {
    @Published private(set) var permissionGranted = false
    private var hasRequestedAutomatically = false

    private let permissionService: ScreenRecordingPermissionService
    private let onContinue: () -> Void

    init(
        permissionService: ScreenRecordingPermissionService,
        onContinue: @escaping () -> Void
    ) {
        self.permissionService = permissionService
        self.onContinue = onContinue
        refreshStatus()
    }

    func refreshStatus() {
        permissionGranted = permissionService.currentStatus() == .granted
        if permissionGranted {
            onContinue()
        }
    }

    func requestPermissionIfNeeded() {
        guard !hasRequestedAutomatically, !permissionGranted else {
            if permissionGranted {
                onContinue()
            }
            return
        }

        hasRequestedAutomatically = true
        requestPermission()
    }

    func requestPermission() {
        let granted = permissionService.requestAccess()
        refreshStatus()
        if granted || permissionGranted {
            onContinue()
        }
    }

    func checkPermissionAgain() {
        refreshStatus()
    }

    func openSystemSettings() {
        permissionService.openSystemSettings()
    }
}
