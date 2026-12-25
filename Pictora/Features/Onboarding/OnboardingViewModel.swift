import Foundation

@MainActor
final class OnboardingViewModel: ObservableObject {
    @Published private(set) var permissionGranted = false
    @Published private(set) var isRequesting = false
    private var hasRequestedAutomatically = false

    private let permissionService: ScreenRecordingPermissionProviding
    private let onContinue: () -> Void

    init(
        permissionService: ScreenRecordingPermissionProviding,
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
        isRequesting = true
        let granted = permissionService.requestAccess()
        isRequesting = false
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
