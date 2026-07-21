import SwiftUI

struct AnnotationCanvasView: View {
    @ObservedObject var viewModel: AnnotationEditorViewModel
    @Environment(\.displayScale) private var displayScale
    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?
    @State private var inProgressPoints: [CGPoint] = []
    @State private var isDrawing = false

    var body: some View {
        Group {
            if viewModel.selectedTool == .crop || viewModel.zoomMode == .fit {
                GeometryReader { geometry in
                    let sourceRect = activeSourceRect
                    let transform = AnnotationViewportTransform(
                        sourceRect: sourceRect,
                        canvasSize: geometry.size,
                        mode: .fit,
                        backingScale: displayScale
                    )
                    let request = previewRequest(transform: transform)
                    canvasContent(transform: transform, canvasSize: geometry.size, previewRequest: request)
                        .task(id: request) {
                            requestPreview(request)
                        }
                }
            } else {
                ScrollView([.horizontal, .vertical]) {
                    let sourceRect = activeSourceRect
                    let transform = AnnotationViewportTransform(
                        sourceRect: sourceRect,
                        canvasSize: sourceRect.size,
                        mode: .actualSize,
                        backingScale: displayScale
                    )
                    let request = previewRequest(transform: transform)
                    canvasContent(transform: transform, canvasSize: transform.displayRect.size, previewRequest: request)
                        .frame(width: transform.displayRect.width, height: transform.displayRect.height)
                        .task(id: request) {
                            requestPreview(request)
                        }
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .clipped()
        .onDisappear { viewModel.cancelPendingPreview() }
    }

    private var activeSourceRect: CGRect {
        viewModel.selectedTool == .crop ? viewModel.document.sourceBounds : viewModel.document.cropRect
    }

    private func previewRequest(transform: AnnotationViewportTransform) -> PreviewRequest {
        PreviewRequest(
            documentRevision: viewModel.documentRevision,
            blurRevision: viewModel.blurRevision,
            sourceRect: transform.sourceRect,
            pixelWidth: max(1, Int(ceil(transform.displayRect.width * displayScale))),
            pixelHeight: max(1, Int(ceil(transform.displayRect.height * displayScale)))
        )
    }

    private func requestPreview(_ request: PreviewRequest) {
        viewModel.requestPreview(
            sourceRect: request.sourceRect,
            pixelWidth: request.pixelWidth,
            pixelHeight: request.pixelHeight
        )
    }

    @ViewBuilder
    private func canvasContent(transform: AnnotationViewportTransform, canvasSize: CGSize, previewRequest: PreviewRequest) -> some View {
        ZStack {
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(nsColor: .windowBackgroundColor)))

                if let preview = viewModel.preview,
                   preview.key.isGeometryCompatible(with: previewRequest.previewKey) {
                    let image = Image(preview.image, scale: 1, label: Text(""))
                    context.draw(image, in: transform.displayRect)
                }

                if viewModel.selectedTool == .crop {
                    drawCropOverlay(in: &context, transform: transform, canvasSize: size)
                } else if let mark = inProgressMark {
                    drawTransientMark(mark, in: &context, transform: transform)
                }
            }
            .contentShape(Rectangle())
            .gesture(canvasGesture(transform: transform))
            .simultaneousGesture(textDoubleClickGesture(transform: transform))

            if let draft = viewModel.textDraft {
                let draftOrigin = transform.sourceToView(draft.origin)
                let draftFontSize = draft.fontSize * transform.scale
                let metrics = AnnotationTextLayout.metrics(text: draft.text, fontSize: draft.fontSize)
                let draftSize = CGSize(
                    width: metrics.size.width * transform.scale,
                    height: metrics.size.height * transform.scale
                )
                let minWidth: CGFloat = max(120, draftSize.width)
                let minHeight: CGFloat = max(32, draftSize.height)

                AnnotationTextEditor(
                    text: Binding(
                        get: { draft.text },
                        set: { viewModel.updateTextDraft($0) }
                    ),
                    fontSize: draftFontSize,
                    textColor: draft.color.nsColor,
                    onCommit: { viewModel.commitTextDraft() },
                    onCancel: { viewModel.cancelTextDraft() }
                )
                .frame(width: minWidth, height: minHeight)
                .position(x: draftOrigin.x + minWidth / 2, y: draftOrigin.y + minHeight / 2)
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(Color.accentColor, lineWidth: 1)
                        .allowsHitTesting(false)
                )
            }
        }
    }

    private func canvasGesture(transform: AnnotationViewportTransform) -> AnyGesture<DragGesture.Value> {
        if viewModel.selectedTool == .crop {
            return cropGesture(transform: transform)
        }
        return drawingGesture(transform: transform)
    }

    private func textDoubleClickGesture(transform: AnnotationViewportTransform) -> some Gesture {
        SpatialTapGesture(count: 2)
            .onEnded { value in
                guard viewModel.selectedTool == .text,
                      transform.displayRect.contains(value.location) else { return }
                let point = clamp(transform.viewToSource(value.location), to: viewModel.document.cropRect)
                viewModel.beginTextDraft(at: point)
            }
    }

    private func drawingGesture(transform: AnnotationViewportTransform) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard viewModel.selectedTool != .text,
                          transform.displayRect.contains(value.location) else { return }
                    let point = clamp(transform.viewToSource(value.location), to: viewModel.document.cropRect)

                    switch viewModel.selectedTool {
                    case .pencil, .blur:
                        if !isDrawing {
                            isDrawing = true
                            inProgressPoints = [point]
                        } else {
                            inProgressPoints.append(point)
                        }
                    case .rectangle, .arrow, .line:
                        if !isDrawing {
                            isDrawing = true
                            dragStart = point
                        }
                        dragCurrent = point
                    case .crop, .text:
                        break
                    }
                }
                .onEnded { _ in
                    guard isDrawing else { return }
                    isDrawing = false
                    commitDrawing()
                }
        )
    }

    private func commitDrawing() {
        switch viewModel.selectedTool {
        case .pencil:
            if inProgressPoints.count > 1 {
                viewModel.commitMark(.pencil(PencilStroke(
                    points: inProgressPoints,
                    color: viewModel.selectedColor,
                    width: viewModel.strokeWidth
                )))
            }
        case .blur:
            if !inProgressPoints.isEmpty {
                viewModel.commitMark(.blur(BlurStroke(
                    points: inProgressPoints,
                    brushDiameter: viewModel.blurBrushSize,
                    blurRadius: viewModel.blurStrength
                )))
            }
        case .rectangle:
            if let start = dragStart, let end = dragCurrent {
                viewModel.commitMark(.rectangle(RectangleMark(
                    rect: normalizedRect(from: start, to: end),
                    color: viewModel.selectedColor,
                    strokeWidth: viewModel.strokeWidth,
                    fillEnabled: viewModel.shapeFillEnabled
                )))
            }
        case .arrow:
            if let start = dragStart, let end = dragCurrent {
                viewModel.commitMark(.arrow(LineMark(
                    start: start,
                    end: end,
                    color: viewModel.selectedColor,
                    strokeWidth: viewModel.strokeWidth
                )))
            }
        case .line:
            if let start = dragStart, let end = dragCurrent {
                viewModel.commitMark(.line(LineMark(
                    start: start,
                    end: end,
                    color: viewModel.selectedColor,
                    strokeWidth: viewModel.strokeWidth
                )))
            }
        case .crop, .text:
            break
        }
        inProgressPoints = []
        dragStart = nil
        dragCurrent = nil
    }

    private var inProgressMark: AnnotationMark? {
        switch viewModel.selectedTool {
        case .pencil where inProgressPoints.count > 1:
            return .pencil(PencilStroke(points: inProgressPoints, color: viewModel.selectedColor, width: viewModel.strokeWidth))
        case .blur where !inProgressPoints.isEmpty:
            return .blur(BlurStroke(points: inProgressPoints, brushDiameter: viewModel.blurBrushSize, blurRadius: viewModel.blurStrength))
        case .rectangle where dragStart != nil && dragCurrent != nil:
            return .rectangle(RectangleMark(
                rect: normalizedRect(from: dragStart!, to: dragCurrent!),
                color: viewModel.selectedColor,
                strokeWidth: viewModel.strokeWidth,
                fillEnabled: viewModel.shapeFillEnabled
            ))
        case .arrow where dragStart != nil && dragCurrent != nil:
            return .arrow(LineMark(start: dragStart!, end: dragCurrent!, color: viewModel.selectedColor, strokeWidth: viewModel.strokeWidth))
        case .line where dragStart != nil && dragCurrent != nil:
            return .line(LineMark(start: dragStart!, end: dragCurrent!, color: viewModel.selectedColor, strokeWidth: viewModel.strokeWidth))
        default:
            return nil
        }
    }

    private func drawTransientMark(_ mark: AnnotationMark, in context: inout GraphicsContext, transform: AnnotationViewportTransform) {
        switch mark {
        case .pencil(let stroke):
            context.stroke(
                viewPath(points: stroke.points, transform: transform),
                with: .color(Color(nsColor: stroke.color.nsColor)),
                style: StrokeStyle(lineWidth: stroke.width * transform.scale, lineCap: .round, lineJoin: .round)
            )
        case .blur(let stroke):
            context.stroke(
                viewPath(points: stroke.points, transform: transform),
                with: .color(.blue.opacity(0.28)),
                style: StrokeStyle(lineWidth: stroke.brushDiameter * transform.scale, lineCap: .round, lineJoin: .round)
            )
        case .rectangle(let rectangle):
            let rect = transform.sourceToView(rectangle.rect)
            if rectangle.fillEnabled {
                context.fill(Path(rect), with: .color(Color(nsColor: rectangle.color.nsColor).opacity(0.2)))
            }
            context.stroke(Path(rect), with: .color(Color(nsColor: rectangle.color.nsColor)), lineWidth: rectangle.strokeWidth * transform.scale)
        case .arrow(let line):
            let viewLine = transformedLine(line, transform: transform)
            context.stroke(Path(AnnotationGeometry.linePath(viewLine)), with: .color(Color(nsColor: line.color.nsColor)), lineWidth: line.strokeWidth * transform.scale)
            context.fill(Path(AnnotationGeometry.arrowheadPath(viewLine)), with: .color(Color(nsColor: line.color.nsColor)))
        case .line(let line):
            let viewLine = transformedLine(line, transform: transform)
            context.stroke(Path(AnnotationGeometry.linePath(viewLine)), with: .color(Color(nsColor: line.color.nsColor)), lineWidth: line.strokeWidth * transform.scale)
        case .text:
            break
        }
    }

    private func cropGesture(transform: AnnotationViewportTransform) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let point = clamp(transform.viewToSource(value.location), to: viewModel.document.sourceBounds)
                    switch viewModel.cropInteraction {
                    case .idle:
                        let cropRect = viewModel.document.cropRect
                        if let handle = hitTestHandle(at: value.location, cropRect: cropRect, transform: transform) {
                            viewModel.cropInteraction = .resizing(handle: handle, startPoint: point, original: cropRect, draft: cropRect)
                        } else if transform.sourceToView(cropRect).contains(value.location) {
                            viewModel.cropInteraction = .moving(startPoint: point, original: cropRect, draft: cropRect)
                        } else {
                            viewModel.cropInteraction = .creating(anchor: point, draft: CGRect(origin: point, size: .zero))
                        }
                    case .creating(let anchor, _):
                        viewModel.cropInteraction = .creating(anchor: anchor, draft: viewModel.document.normalizedCropRect(normalizedRect(from: anchor, to: point)))
                    case .moving(let start, let original, _):
                        let delta = CGPoint(x: point.x - start.x, y: point.y - start.y)
                        let moved = movedCrop(original, by: delta, bounds: viewModel.document.sourceBounds)
                        viewModel.cropInteraction = .moving(startPoint: start, original: original, draft: moved)
                    case .resizing(let handle, let start, let original, _):
                        let resized = resizedCrop(original, handle: handle, point: point)
                        viewModel.cropInteraction = .resizing(handle: handle, startPoint: start, original: original, draft: viewModel.document.normalizedCropRect(resized))
                    }
                }
                .onEnded { _ in
                    if let draft = viewModel.cropInteraction.draftRect {
                        viewModel.commitCropRect(draft)
                    }
                    viewModel.cancelCropInteraction()
                }
        )
    }

    private func drawCropOverlay(in context: inout GraphicsContext, transform: AnnotationViewportTransform, canvasSize: CGSize) {
        let crop = viewModel.cropInteraction.draftRect ?? viewModel.document.cropRect
        let cropViewRect = transform.sourceToView(crop)
        var overlay = Path()
        overlay.addRect(transform.displayRect)
        overlay.addRect(cropViewRect)
        context.fill(overlay, with: .color(.black.opacity(0.42)), style: FillStyle(eoFill: true))
        context.stroke(Path(cropViewRect), with: .color(.white), lineWidth: 2)

        let thirdWidth = cropViewRect.width / 3
        let thirdHeight = cropViewRect.height / 3
        var guides = Path()
        for index in 1...2 {
            guides.move(to: CGPoint(x: cropViewRect.minX + thirdWidth * CGFloat(index), y: cropViewRect.minY))
            guides.addLine(to: CGPoint(x: cropViewRect.minX + thirdWidth * CGFloat(index), y: cropViewRect.maxY))
            guides.move(to: CGPoint(x: cropViewRect.minX, y: cropViewRect.minY + thirdHeight * CGFloat(index)))
            guides.addLine(to: CGPoint(x: cropViewRect.maxX, y: cropViewRect.minY + thirdHeight * CGFloat(index)))
        }
        context.stroke(guides, with: .color(.white.opacity(0.45)), lineWidth: 1)

        for center in handleCenters(for: cropViewRect).values {
            let handle = CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)
            context.fill(Path(roundedRect: handle, cornerRadius: 2), with: .color(.white))
            context.stroke(Path(roundedRect: handle, cornerRadius: 2), with: .color(.black.opacity(0.55)), lineWidth: 1)
        }
    }

    private func hitTestHandle(at point: CGPoint, cropRect: CGRect, transform: AnnotationViewportTransform) -> CropHandle? {
        let centers = handleCenters(for: transform.sourceToView(cropRect))
        return centers.first { _, center in
            abs(point.x - center.x) <= 12 && abs(point.y - center.y) <= 12
        }?.key
    }

    private func handleCenters(for rect: CGRect) -> [CropHandle: CGPoint] {
        [
            .topLeft: CGPoint(x: rect.minX, y: rect.minY),
            .top: CGPoint(x: rect.midX, y: rect.minY),
            .topRight: CGPoint(x: rect.maxX, y: rect.minY),
            .right: CGPoint(x: rect.maxX, y: rect.midY),
            .bottomRight: CGPoint(x: rect.maxX, y: rect.maxY),
            .bottom: CGPoint(x: rect.midX, y: rect.maxY),
            .bottomLeft: CGPoint(x: rect.minX, y: rect.maxY),
            .left: CGPoint(x: rect.minX, y: rect.midY)
        ]
    }

    private func resizedCrop(_ rect: CGRect, handle: CropHandle, point: CGPoint) -> CGRect {
        var minX = rect.minX
        var minY = rect.minY
        var maxX = rect.maxX
        var maxY = rect.maxY
        switch handle {
        case .topLeft: minX = point.x; minY = point.y
        case .top: minY = point.y
        case .topRight: maxX = point.x; minY = point.y
        case .right: maxX = point.x
        case .bottomRight: maxX = point.x; maxY = point.y
        case .bottom: maxY = point.y
        case .bottomLeft: minX = point.x; maxY = point.y
        case .left: minX = point.x
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).standardized
    }

    private func movedCrop(_ rect: CGRect, by delta: CGPoint, bounds: CGRect) -> CGRect {
        let x = min(max(bounds.minX, rect.minX + delta.x), bounds.maxX - rect.width)
        let y = min(max(bounds.minY, rect.minY + delta.y), bounds.maxY - rect.height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: rect.width, height: rect.height)
    }

    private func viewPath(points: [CGPoint], transform: AnnotationViewportTransform) -> Path {
        Path(AnnotationGeometry.strokePath(points: points.map(transform.sourceToView)))
    }

    private func transformedLine(_ line: LineMark, transform: AnnotationViewportTransform) -> LineMark {
        LineMark(
            id: line.id,
            start: transform.sourceToView(line.start),
            end: transform.sourceToView(line.end),
            color: line.color,
            strokeWidth: line.strokeWidth * transform.scale
        )
    }

    private func clamp(_ point: CGPoint, to rect: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, rect.minX), rect.maxX),
            y: min(max(point.y, rect.minY), rect.maxY)
        )
    }

    private func normalizedRect(from first: CGPoint, to second: CGPoint) -> CGRect {
        CGRect(
            x: min(first.x, second.x),
            y: min(first.y, second.y),
            width: abs(first.x - second.x),
            height: abs(first.y - second.y)
        )
    }
}

private struct PreviewRequest: Hashable {
    let documentRevision: UInt64
    let blurRevision: UInt64
    let sourceRect: CGRect
    let pixelWidth: Int
    let pixelHeight: Int

    var previewKey: AnnotationPreviewKey {
        AnnotationPreviewKey(
            documentRevision: documentRevision,
            blurRevision: blurRevision,
            sourceRect: sourceRect,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight
        )
    }
}
