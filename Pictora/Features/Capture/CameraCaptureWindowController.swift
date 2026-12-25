import AppKit
import SwiftUI

@MainActor
protocol CameraCapturePresenting {
    func present()
    func shutdown()
}

@MainActor
final class CameraCaptureWindowController: NSWindowController, NSWindowDelegate, CameraCapturePresenting {
    let model: CameraCaptureController

    init(
        preferences: AppPreferences,
        permissionService: CameraPermissionProviding,
        session: CameraCaptureSession,
        scheduler: CameraCaptureTimeoutScheduling,
        onPhotoCaptured: @escaping (Data) -> Void,
        onCaptureFailed: @escaping (Error) -> Void
    ) {
        model = CameraCaptureController(
            session: session,
            permissionService: permissionService,
            preferences: preferences,
            scheduler: scheduler
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 480),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Pictora Camera"
        window.isReleasedWhenClosed = false

        super.init(window: window)

        window.delegate = self
        window.contentView = NSHostingView(rootView: CameraCaptureView(model: model))
        model.onFinish = { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .cancelled:
                self.window?.close()
            case .photo(let data):
                onPhotoCaptured(data)
                self.window?.close()
            case .failure(let error):
                onCaptureFailed(error)
                self.window?.close()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        guard let window else { return }
        if !window.isVisible {
            model.start()
            window.center()
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func shutdown() {
        model.cancel()
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        model.cancel()
    }
}
