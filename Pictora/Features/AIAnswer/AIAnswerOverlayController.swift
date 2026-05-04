import AppKit
import SwiftUI

@MainActor
final class AIAnswerOverlayController {
    private var window: NSWindow?
    private var state: AIAnswerOverlayState = .idle
    private let clipboardService: ClipboardService

    init(clipboardService: ClipboardService) {
        self.clipboardService = clipboardService
    }

    func show() {
        if window == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 340, height: 400),
                styleMask: [.nonactivatingPanel, .borderless, .resizable],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.hasShadow = true
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.ignoresMouseEvents = false
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            panel.isMovableByWindowBackground = true
            panel.becomesKeyOnlyIfNeeded = true
            panel.minSize = NSSize(width: 300, height: 200)
            panel.maxSize = NSSize(width: 600, height: NSScreen.main?.visibleFrame.height ?? 1000)
            panel.alphaValue = 0
            window = panel
        }

        state = .idle
        render()
        positionTopRight()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.window?.animator().alphaValue = 1
        } completionHandler: {
            self.window?.orderFrontRegardless()
            self.positionTopRight()
        }
    }

    func hide() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.window?.animator().alphaValue = 0
        } completionHandler: {
            self.window?.orderOut(nil)
        }
    }

    func setState(_ newState: AIAnswerOverlayState) {
        state = newState
        render()
        positionTopRight()

        if case .copied = newState {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.2))
                if case .copied = self.state {
                    self.state = .idle
                    self.render()
                    self.positionTopRight()
                }
            }
        }
    }

    private func render() {
        guard let window else { return }

        let content = AIAnswerOverlayView(state: state) { [weak self] in
            guard let self else { return }
            self.setState(.idle)
        }

        let hostingView = NSHostingView(rootView: content)
        window.contentView = hostingView
        hostingView.frame = window.contentView?.bounds ?? .zero
    }

    private func positionTopRight() {
        guard let window,
              let screen = NSScreen.main else { return }

        let visible = screen.visibleFrame
        let size = window.frame.size
        let x = visible.maxX - size.width - 20
        let y = visible.maxY - size.height - 20
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
