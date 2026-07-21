import AppKit
import Foundation

enum AnnotationTool: String, CaseIterable {
    case crop
    case pencil
    case blur
    case rectangle
    case arrow
    case line
    case text
}

enum AnnotationZoomMode: String, CaseIterable {
    case fit
    case actualSize
}

enum AnnotationColor: String, CaseIterable {
    case red
    case yellow
    case green
    case blue
    case black

    var nsColor: NSColor {
        switch self {
        case .red: return NSColor(calibratedRed: 1, green: 0.23, blue: 0.19, alpha: 1)
        case .yellow: return NSColor(calibratedRed: 1, green: 0.8, blue: 0, alpha: 1)
        case .green: return NSColor(calibratedRed: 0.3, green: 0.85, blue: 0.39, alpha: 1)
        case .blue: return NSColor(calibratedRed: 0, green: 0.48, blue: 1, alpha: 1)
        case .black: return NSColor(calibratedRed: 0, green: 0, blue: 0, alpha: 1)
        }
    }
}

struct AnnotationDocument: Equatable {
    static let minimumCropDimension: CGFloat = 24

    var sourcePixelSize: CGSize
    var cropRect: CGRect
    var marks: [AnnotationMark]

    var sourceBounds: CGRect {
        CGRect(origin: .zero, size: sourcePixelSize)
    }

    func normalizedCropRect(_ candidate: CGRect) -> CGRect {
        let standardized = candidate.standardized
        guard standardized.isFinite, !standardized.isNull else {
            return cropRect
        }

        let minX = max(0, floor(standardized.minX))
        let minY = max(0, floor(standardized.minY))
        let maxX = min(sourcePixelSize.width, ceil(standardized.maxX))
        let maxY = min(sourcePixelSize.height, ceil(standardized.maxY))

        var rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        if rect.width < Self.minimumCropDimension {
            rect.size.width = min(Self.minimumCropDimension, sourcePixelSize.width)
            rect.origin.x = min(max(0, rect.origin.x), sourcePixelSize.width - rect.width)
        }
        if rect.height < Self.minimumCropDimension {
            rect.size.height = min(Self.minimumCropDimension, sourcePixelSize.height)
            rect.origin.y = min(max(0, rect.origin.y), sourcePixelSize.height - rect.height)
        }
        return rect
    }
}

private extension CGRect {
    var isFinite: Bool {
        origin.x.isFinite && origin.y.isFinite && width.isFinite && height.isFinite
    }
}

enum AnnotationMark: Equatable, Identifiable {
    var id: UUID {
        switch self {
        case .pencil(let value): return value.id
        case .blur(let value): return value.id
        case .rectangle(let value): return value.id
        case .arrow(let value): return value.id
        case .line(let value): return value.id
        case .text(let value): return value.id
        }
    }

    case pencil(PencilStroke)
    case blur(BlurStroke)
    case rectangle(RectangleMark)
    case arrow(LineMark)
    case line(LineMark)
    case text(TextMark)
}

struct PencilStroke: Equatable {
    let id: UUID
    var points: [CGPoint]
    let color: AnnotationColor
    let width: CGFloat

    init(id: UUID = UUID(), points: [CGPoint] = [], color: AnnotationColor, width: CGFloat) {
        self.id = id
        self.points = points
        self.color = color
        self.width = width
    }
}

struct BlurStroke: Equatable {
    let id: UUID
    var points: [CGPoint]
    let brushDiameter: CGFloat
    let blurRadius: CGFloat

    init(id: UUID = UUID(), points: [CGPoint] = [], brushDiameter: CGFloat, blurRadius: CGFloat) {
        self.id = id
        self.points = points
        self.brushDiameter = brushDiameter
        self.blurRadius = blurRadius
    }
}

struct RectangleMark: Equatable {
    let id: UUID
    let rect: CGRect
    let color: AnnotationColor
    let strokeWidth: CGFloat
    let fillEnabled: Bool

    init(id: UUID = UUID(), rect: CGRect, color: AnnotationColor, strokeWidth: CGFloat, fillEnabled: Bool) {
        self.id = id
        self.rect = rect
        self.color = color
        self.strokeWidth = strokeWidth
        self.fillEnabled = fillEnabled
    }
}

struct LineMark: Equatable {
    let id: UUID
    let start: CGPoint
    let end: CGPoint
    let color: AnnotationColor
    let strokeWidth: CGFloat

    init(id: UUID = UUID(), start: CGPoint, end: CGPoint, color: AnnotationColor, strokeWidth: CGFloat) {
        self.id = id
        self.start = start
        self.end = end
        self.color = color
        self.strokeWidth = strokeWidth
    }
}

struct TextMark: Equatable {
    let id: UUID
    let origin: CGPoint
    let text: String
    let color: AnnotationColor
    let fontSize: CGFloat

    init(id: UUID = UUID(), origin: CGPoint, text: String, color: AnnotationColor, fontSize: CGFloat) {
        self.id = id
        self.origin = origin
        self.text = text
        self.color = color
        self.fontSize = fontSize
    }
}

struct TextAnnotationDraft: Equatable, Identifiable {
    let id: UUID
    let origin: CGPoint
    var text: String
    let color: AnnotationColor
    let fontSize: CGFloat
}
