import AppKit
import CoreImage

final class AnnotationRenderer {
    private let ciContext = CIContext(options: [
        .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any,
        .outputColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any
    ])

    func render(
        source: CGImage,
        document: AnnotationDocument,
        sourceRect: CGRect? = nil,
        scale: CGFloat = 1
    ) throws -> CGImage {
        let rect = document.normalizedCropRect(sourceRect ?? document.cropRect)
        let outputWidth = Int(rect.width * scale)
        let outputHeight = Int(rect.height * scale)
        guard outputWidth > 0, outputHeight > 0 else {
            throw AnnotationRendererError.emptyOutput
        }

        let targetSize = CGSize(width: outputWidth, height: outputHeight)
        let raster = try renderRasterBase(source: source, document: document, sourceRect: rect, targetPixelSize: targetSize)
        return try compositeVectorMarks(onto: raster, document: document, sourceRect: rect, targetPixelSize: targetSize)
    }

    func renderRasterBase(
        source: CGImage,
        document: AnnotationDocument,
        sourceRect: CGRect,
        targetPixelSize: CGSize
    ) throws -> CGImage {
        let outputWidth = Int(targetPixelSize.width)
        let outputHeight = Int(targetPixelSize.height)
        guard outputWidth > 0, outputHeight > 0 else {
            throw AnnotationRendererError.emptyOutput
        }

        let baseImage = try blurredSource(source: source, document: document)
        guard let croppedBase = baseImage.cropping(to: sourceRect) else {
            throw AnnotationRendererError.renderingFailed
        }

        let colorSpace = source.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: outputWidth,
            height: outputHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw AnnotationRendererError.contextCreationFailed
        }

        context.interpolationQuality = .high
        context.draw(croppedBase, in: CGRect(x: 0, y: 0, width: outputWidth, height: outputHeight))

        guard let result = context.makeImage() else {
            throw AnnotationRendererError.renderingFailed
        }
        return result
    }

    func compositeVectorMarks(
        onto base: CGImage,
        document: AnnotationDocument,
        sourceRect: CGRect,
        targetPixelSize: CGSize
    ) throws -> CGImage {
        let outputWidth = Int(targetPixelSize.width)
        let outputHeight = Int(targetPixelSize.height)
        let scaleX = targetPixelSize.width / sourceRect.width
        let scaleY = targetPixelSize.height / sourceRect.height

        let colorSpace = base.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: outputWidth,
            height: outputHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw AnnotationRendererError.contextCreationFailed
        }

        context.interpolationQuality = .high
        context.draw(base, in: CGRect(x: 0, y: 0, width: outputWidth, height: outputHeight))

        context.saveGState()
        context.translateBy(x: 0, y: CGFloat(outputHeight))
        context.scaleBy(x: scaleX, y: -scaleY)
        context.translateBy(x: -sourceRect.minX, y: -sourceRect.minY)
        context.clip(to: sourceRect)
        drawVectorMarks(in: context, marks: document.marks)
        context.restoreGState()

        guard let result = context.makeImage() else {
            throw AnnotationRendererError.renderingFailed
        }
        return result
    }

    private func blurredSource(source: CGImage, document: AnnotationDocument) throws -> CGImage {
        let grouped = Dictionary(grouping: document.marks.compactMap { mark -> BlurStroke? in
            if case .blur(let stroke) = mark { return stroke }
            return nil
        }, by: { $0.blurRadius })

        guard !grouped.isEmpty else { return source }

        let extent = CGRect(origin: .zero, size: document.sourcePixelSize)
        var current = CIImage(cgImage: source)

        for radius in grouped.keys.sorted() {
            guard let strokes = grouped[radius],
                  let mask = buildBlurMask(strokes: strokes, sourceSize: document.sourcePixelSize) else {
                continue
            }

            let blurred = current
                .clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
                .cropped(to: extent)

            current = blurred
                .applyingFilter("CIBlendWithMask", parameters: [
                    kCIInputBackgroundImageKey: current,
                    kCIInputMaskImageKey: CIImage(cgImage: mask)
                ])
                .cropped(to: extent)
        }

        guard let rendered = ciContext.createCGImage(current, from: extent) else {
            throw AnnotationRendererError.renderingFailed
        }
        return rendered
    }

    private func buildBlurMask(strokes: [BlurStroke], sourceSize: CGSize) -> CGImage? {
        let width = Int(sourceSize.width)
        let height = Int(sourceSize.height)
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }

        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.setStrokeColor(gray: 1, alpha: 1)
        context.setFillColor(gray: 1, alpha: 1)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setShouldAntialias(true)

        for stroke in strokes {
            context.setLineWidth(stroke.brushDiameter)
            if stroke.points.count == 1, let point = stroke.points.first {
                let radius = stroke.brushDiameter / 2
                context.fillEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: stroke.brushDiameter, height: stroke.brushDiameter))
            } else {
                context.addPath(AnnotationGeometry.strokePath(points: stroke.points))
                context.strokePath()
            }
        }

        return context.makeImage()
    }

    private func drawVectorMarks(in context: CGContext, marks: [AnnotationMark]) {
        for mark in marks {
            switch mark {
            case .pencil(let stroke):
                context.saveGState()
                context.setStrokeColor(stroke.color.nsColor.cgColor)
                context.setLineWidth(stroke.width)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.addPath(AnnotationGeometry.strokePath(points: stroke.points))
                context.strokePath()
                context.restoreGState()
            case .blur:
                break
            case .rectangle(let rectangle):
                context.saveGState()
                if rectangle.fillEnabled {
                    context.setFillColor(rectangle.color.nsColor.withAlphaComponent(0.2).cgColor)
                    context.addPath(AnnotationGeometry.rectanglePath(rectangle.rect))
                    context.fillPath()
                }
                context.setStrokeColor(rectangle.color.nsColor.cgColor)
                context.setLineWidth(rectangle.strokeWidth)
                context.addPath(AnnotationGeometry.rectanglePath(rectangle.rect))
                context.strokePath()
                context.restoreGState()
            case .arrow(let line):
                context.saveGState()
                context.setStrokeColor(line.color.nsColor.cgColor)
                context.setFillColor(line.color.nsColor.cgColor)
                context.setLineWidth(line.strokeWidth)
                context.setLineCap(.round)
                context.addPath(AnnotationGeometry.linePath(line))
                context.strokePath()
                context.addPath(AnnotationGeometry.arrowheadPath(line))
                context.fillPath()
                context.restoreGState()
            case .line(let line):
                context.saveGState()
                context.setStrokeColor(line.color.nsColor.cgColor)
                context.setLineWidth(line.strokeWidth)
                context.setLineCap(.round)
                context.addPath(AnnotationGeometry.linePath(line))
                context.strokePath()
                context.restoreGState()
            case .text(let textMark):
                context.saveGState()
                AnnotationTextLayout.draw(
                    text: textMark.text,
                    origin: textMark.origin,
                    fontSize: textMark.fontSize,
                    color: textMark.color.nsColor.cgColor,
                    in: context
                )
                context.restoreGState()
            }
        }
    }
}

enum AnnotationRendererError: Error {
    case emptyOutput
    case contextCreationFailed
    case renderingFailed
}
