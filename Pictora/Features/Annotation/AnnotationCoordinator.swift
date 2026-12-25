import AppKit
import Foundation

@MainActor
final class AnnotationCoordinator: ObservableObject {
    @Published private(set) var availability: AnnotationAvailability = .noCaptures
    @Published private(set) var lastExportPath: String?
    @Published private(set) var lastExportError: String?

    private let historyStore: CaptureHistoryStore
    private let exportService: AnnotationExportService

    private var latestSourceImage: CGImage?
    private var latestSourceURL: URL?
    private var latestRecord: CaptureRecord?

    init(
        historyStore: CaptureHistoryStore,
        exportService: AnnotationExportService
    ) {
        self.historyStore = historyStore
        self.exportService = exportService
    }

    func refreshAvailability() {
        let eligible = historyStore.records.first { record in
            guard record.captureMode == .image || record.captureMode == .camera else { return false }
            let path = (record.imagePath as NSString).expandingTildeInPath
            return FileManager.default.fileExists(atPath: path)
        }

        guard let record = eligible else {
            if historyStore.records.isEmpty {
                availability = .noCaptures
            } else if historyStore.records.contains(where: { $0.captureMode == .image || $0.captureMode == .camera }) {
                availability = .sourceUnavailable
            } else {
                availability = .noImageModeCapture
            }
            latestSourceImage = nil
            latestSourceURL = nil
            latestRecord = nil
            return
        }

        let path = (record.imagePath as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: path)

        guard let nsImage = NSImage(contentsOfFile: path),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            availability = .sourceUnreadable
            latestSourceImage = nil
            latestSourceURL = nil
            latestRecord = nil
            return
        }

        latestSourceImage = cgImage
        latestSourceURL = url
        latestRecord = record
        availability = .ready(record)
    }

    func loadImageForEditing() -> (source: CGImage, url: URL, record: CaptureRecord)? {
        guard case .ready = availability,
              let image = latestSourceImage,
              let url = latestSourceURL,
              let record = latestRecord else {
            return nil
        }
        return (image, url, record)
    }

    func didExport(path: String) {
        lastExportPath = path
        lastExportError = nil
    }

    func didFailExport(error: Error) {
        lastExportError = error.localizedDescription
    }
}

enum AnnotationAvailability {
    case ready(CaptureRecord)
    case noCaptures
    case noImageModeCapture
    case sourceUnavailable
    case sourceUnreadable
}
