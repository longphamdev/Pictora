import CoreGraphics

struct AnnotationViewportTransform {
    let sourceRect: CGRect
    let displayRect: CGRect
    let scale: CGFloat

    init(sourceRect: CGRect, canvasSize: CGSize, mode: AnnotationZoomMode, backingScale: CGFloat) {
        self.sourceRect = sourceRect

        switch mode {
        case .fit:
            let widthScale = canvasSize.width / sourceRect.width
            let heightScale = canvasSize.height / sourceRect.height
            let fittedScale = min(widthScale, heightScale)
            let size = CGSize(width: sourceRect.width * fittedScale, height: sourceRect.height * fittedScale)
            let origin = CGPoint(
                x: (canvasSize.width - size.width) / 2,
                y: (canvasSize.height - size.height) / 2
            )
            let alignedOrigin = CGPoint(
                x: (origin.x * backingScale).rounded() / backingScale,
                y: (origin.y * backingScale).rounded() / backingScale
            )
            self.displayRect = CGRect(origin: alignedOrigin, size: size)
            self.scale = fittedScale
        case .actualSize:
            let actualScale = 1 / backingScale
            self.displayRect = CGRect(
                origin: .zero,
                size: CGSize(width: sourceRect.width * actualScale, height: sourceRect.height * actualScale)
            )
            self.scale = actualScale
        }
    }

    func sourceToView(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: displayRect.minX + (point.x - sourceRect.minX) * scale,
            y: displayRect.minY + (point.y - sourceRect.minY) * scale
        )
    }

    func viewToSource(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: sourceRect.minX + (point.x - displayRect.minX) / scale,
            y: sourceRect.minY + (point.y - displayRect.minY) / scale
        )
    }

    func sourceToView(_ rect: CGRect) -> CGRect {
        let origin = sourceToView(rect.origin)
        return CGRect(
            origin: origin,
            size: CGSize(width: rect.width * scale, height: rect.height * scale)
        )
    }
}
