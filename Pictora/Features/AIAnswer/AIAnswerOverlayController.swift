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
                contentRect: NSRect(x: 0, y: 0, width: 340, height: 100),
                styleMask: [.nonactivatingPanel, .borderless],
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
            if case .answerReady(let answer) = self.state {
                self.clipboardService.copy(text: answer)
                self.setState(.copied)
            }
        }

        let hostingView = NSHostingView(rootView: content)
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let newHeight = max(fittingSize.height + 10, 80)
        let newWidth: CGFloat = 340

        window.contentView = hostingView
        window.setContentSize(NSSize(width: newWidth, height: newHeight))
        hostingView.frame = NSRect(x: 0, y: 0, width: newWidth, height: newHeight)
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
