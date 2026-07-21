import AppKit
import SwiftUI

@MainActor
final class AnnotationEditorViewModel: ObservableObject {
    @Published private(set) var document: AnnotationDocument {
        didSet {
            isDirty = document != initialDocument
            documentRevision &+= 1
            if Self.blurStrokes(in: oldValue) != Self.blurStrokes(in: document) {
                blurRevision &+= 1
            }
        }
    }
    @Published var selectedTool: AnnotationTool = .pencil {
        didSet {
            if selectedTool == .crop {
                previousZoomMode = zoomMode
                zoomMode = .fit
            } else if oldValue == .crop {
                zoomMode = previousZoomMode
            }
        }
    }
    @Published var zoomMode: AnnotationZoomMode = .fit
    @Published var selectedColor: AnnotationColor = .red
    @Published var strokeWidth: CGFloat = 4
    @Published var shapeFillEnabled = false
    @Published var blurBrushSize: CGFloat = 40
    @Published var blurStrength: CGFloat = 10
    @Published var isExporting = false
    @Published var errorMessage: String?
    @Published private(set) var isDirty = false
    @Published var cropInteraction: CropInteraction = .idle
    @Published var textFontSize: CGFloat = 32
    @Published private(set) var textDraft: TextAnnotationDraft?
    @Published private(set) var preview: AnnotationPreview?

    let sourceImage: CGImage
    let sourceURL: URL
    let record: CaptureRecord
    let exportService: AnnotationExportService
    let renderer: AnnotationRenderer

    private var undoStack: [AnnotationDocument] = []
    private var redoStack: [AnnotationDocument] = []
    private let initialDocument: AnnotationDocument
    private var previousZoomMode: AnnotationZoomMode = .fit
    private(set) var documentRevision: UInt64 = 0
    private(set) var blurRevision: UInt64 = 0

    private let previewPipeline = AnnotationPreviewPipeline()
    private var previewTask: Task<Void, Never>?
    private var latestPreviewKey: AnnotationPreviewKey?

    init(
        sourceImage: CGImage,
        sourceURL: URL,
        record: CaptureRecord,
        exportService: AnnotationExportService,
        renderer: AnnotationRenderer
    ) {
        let sourceSize = CGSize(width: sourceImage.width, height: sourceImage.height)
        let document = AnnotationDocument(
            sourcePixelSize: sourceSize,
            cropRect: CGRect(origin: .zero, size: sourceSize),
            marks: []
        )
        self.sourceImage = sourceImage
        self.sourceURL = sourceURL
        self.record = record
        self.exportService = exportService
        self.renderer = renderer
        self.document = document
        self.initialDocument = document
    }

    func requestPreview(sourceRect: CGRect, pixelWidth: Int, pixelHeight: Int) {
        let key = AnnotationPreviewKey(
            documentRevision: documentRevision,
            blurRevision: blurRevision,
            sourceRect: sourceRect,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight
        )
        let documentSnapshot = document
        let sourceSnapshot = sourceImage
        latestPreviewKey = key
        if errorMessage?.hasPrefix("Preview failed:") == true {
            errorMessage = nil
        }
        previewTask?.cancel()
        previewTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await previewPipeline.preview(
                    key: key,
                    source: sourceSnapshot,
                    document: documentSnapshot
                )
                guard !Task.isCancelled, latestPreviewKey == key else { return }
                preview = AnnotationPreview(image: result, key: key)
                if errorMessage?.hasPrefix("Preview failed:") == true {
                    errorMessage = nil
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, latestPreviewKey == key else { return }
                errorMessage = "Preview failed: \(error.localizedDescription)"
            }
        }
    }

    func cancelPendingPreview() {
        previewTask?.cancel()
        previewTask = nil
        latestPreviewKey = nil
    }

    func commitMark(_ mark: AnnotationMark) {
        resolveTextDraft()
        commitMutation { $0.marks.append(mark) }
    }

    func commitCropRect(_ rect: CGRect) {
        resolveTextDraft()
        let normalized = document.normalizedCropRect(rect)
        guard normalized != document.cropRect else { return }
        commitMutation { $0.cropRect = normalized }
    }

    func resetCrop() {
        resolveTextDraft()
        commitCropRect(document.sourceBounds)
    }

    func cancelCropInteraction() {
        cropInteraction = .idle
    }

    func leaveCropMode() {
        cropInteraction = .idle
        if selectedTool == .crop {
            selectedTool = .pencil
        }
    }

    func beginTextDraft(at origin: CGPoint) {
        resolveTextDraft()
        let clamped = CGPoint(
            x: min(max(origin.x, document.cropRect.minX), document.cropRect.maxX),
            y: min(max(origin.y, document.cropRect.minY), document.cropRect.maxY)
        )
        textDraft = TextAnnotationDraft(
            id: UUID(),
            origin: clamped,
            text: "",
            color: selectedColor,
            fontSize: textFontSize
        )
    }

    func updateTextDraft(_ text: String) {
        textDraft?.text = text
    }

    func commitTextDraft() {
        guard let draft = textDraft else { return }
        textDraft = nil
        guard !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        commitMutation { $0.marks.append(.text(TextMark(
            id: draft.id,
            origin: draft.origin,
            text: draft.text,
            color: draft.color,
            fontSize: draft.fontSize
        ))) }
    }

    func cancelTextDraft() {
        textDraft = nil
    }

    func resolveTextDraft() {
        guard textDraft != nil else { return }
        commitTextDraft()
    }

    func undo() {
        resolveTextDraft()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(document)
        document = previous
        cropInteraction = .idle
    }

    func redo() {
        resolveTextDraft()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(document)
        document = next
        cropInteraction = .idle
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func export() async -> URL? {
        resolveTextDraft()
        isExporting = true
        errorMessage = nil
        defer { isExporting = false }
        do {
            return try await exportService.saveAndCopy(
                source: sourceImage,
                document: document,
                beside: sourceURL
            )
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func discardChanges() {
        undoStack.removeAll()
        redoStack.removeAll()
        textDraft = nil
        document = initialDocument
        cropInteraction = .idle
        isDirty = false
    }

    private func commitMutation(_ mutation: (inout AnnotationDocument) -> Void) {
        var updated = document
        mutation(&updated)
        guard updated != document else { return }
        undoStack.append(document)
        if undoStack.count > 50 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
        document = updated
    }

    private static func blurStrokes(in document: AnnotationDocument) -> [BlurStroke] {
        document.marks.compactMap { mark in
            guard case .blur(let stroke) = mark else { return nil }
            return stroke
        }
    }
}

struct AnnotationPreview {
    let image: CGImage
    let key: AnnotationPreviewKey
}

struct AnnotationPreviewKey: Equatable, Hashable {
    let documentRevision: UInt64
    let blurRevision: UInt64
    let sourceRect: CGRect
    let pixelWidth: Int
    let pixelHeight: Int

    func isGeometryCompatible(with other: AnnotationPreviewKey) -> Bool {
        sourceRect == other.sourceRect
            && pixelWidth == other.pixelWidth
            && pixelHeight == other.pixelHeight
    }

    var rasterKey: AnnotationRasterKey {
        AnnotationRasterKey(
            blurRevision: blurRevision,
            sourceRect: sourceRect,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight
        )
    }
}

struct AnnotationRasterKey: Equatable, Hashable {
    let blurRevision: UInt64
    let sourceRect: CGRect
    let pixelWidth: Int
    let pixelHeight: Int
}

actor AnnotationPreviewPipeline {
    private var cachedRasterKey: AnnotationRasterKey?
    private var cachedRasterImage: CGImage?
    private var cachedFinalKey: AnnotationPreviewKey?
    private var cachedFinalImage: CGImage?
    private let renderer = AnnotationRenderer()

    func preview(key: AnnotationPreviewKey, source: CGImage, document: AnnotationDocument) async throws -> CGImage {
        try Task.checkCancellation()
        guard key.pixelWidth > 0, key.pixelHeight > 0 else {
            throw AnnotationRendererError.emptyOutput
        }

        if cachedFinalKey == key, let cachedFinalImage {
            return cachedFinalImage
        }

        let raster: CGImage
        if cachedRasterKey == key.rasterKey, let cachedRasterImage {
            raster = cachedRasterImage
        } else {
            raster = try renderer.renderRasterBase(
                source: source,
                document: document,
                sourceRect: key.sourceRect,
                targetPixelSize: CGSize(width: key.pixelWidth, height: key.pixelHeight)
            )
            cachedRasterKey = key.rasterKey
            cachedRasterImage = raster
        }

        try Task.checkCancellation()
        let composited = try renderer.compositeVectorMarks(
            onto: raster,
            document: document,
            sourceRect: key.sourceRect,
            targetPixelSize: CGSize(width: key.pixelWidth, height: key.pixelHeight)
        )
        try Task.checkCancellation()
        cachedFinalKey = key
        cachedFinalImage = composited
        return composited
    }
}
