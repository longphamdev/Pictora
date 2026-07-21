import CoreGraphics

enum AnnotationGeometry {
    static func strokePath(points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        return path
    }

    static func rectanglePath(_ rect: CGRect) -> CGPath {
        CGPath(rect: rect, transform: nil)
    }

    static func linePath(_ mark: LineMark) -> CGPath {
        let path = CGMutablePath()
        path.move(to: mark.start)
        path.addLine(to: mark.end)
        return path
    }

    static func arrowheadPath(_ mark: LineMark) -> CGPath {
        let angle = atan2(mark.end.y - mark.start.y, mark.end.x - mark.start.x)
        let length = mark.strokeWidth * 4 + 8
        let spread: CGFloat = .pi / 6
        let first = CGPoint(
            x: mark.end.x - length * cos(angle - spread),
            y: mark.end.y - length * sin(angle - spread)
        )
        let second = CGPoint(
            x: mark.end.x - length * cos(angle + spread),
            y: mark.end.y - length * sin(angle + spread)
        )
        let path = CGMutablePath()
        path.move(to: mark.end)
        path.addLine(to: first)
        path.addLine(to: second)
        path.closeSubpath()
        return path
    }
}
