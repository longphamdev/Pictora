import Foundation

struct CaptureRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let createdAt: Date
    let imagePath: String
    let thumbnailPath: String?
    let extractedText: String?
    let uploadedRemotePath: String?
    let uploadStatus: UploadStatus
    let errorMessage: String?
    let captureMode: CaptureClipboardMode?

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        imagePath: String,
        thumbnailPath: String? = nil,
        extractedText: String? = nil,
        uploadedRemotePath: String? = nil,
        uploadStatus: UploadStatus = .notStarted,
        errorMessage: String? = nil,
        captureMode: CaptureClipboardMode? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.imagePath = imagePath
        self.thumbnailPath = thumbnailPath
        self.extractedText = extractedText
        self.uploadedRemotePath = uploadedRemotePath
        self.uploadStatus = uploadStatus
        self.errorMessage = errorMessage
        self.captureMode = captureMode
    }
}

enum UploadStatus: String, Codable {
    case notStarted
    case uploaded
    case failed
    case skipped
}

@MainActor
final class CaptureHistoryStore: ObservableObject {
    @Published private(set) var records: [CaptureRecord] = []

    func add(_ record: CaptureRecord) {
        records.insert(record, at: 0)
    }
}
