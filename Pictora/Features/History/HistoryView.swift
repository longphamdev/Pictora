import SwiftUI

struct HistoryView: View {
    @ObservedObject var historyStore: CaptureHistoryStore

    var body: some View {
        List(historyStore.records) { record in
            VStack(alignment: .leading, spacing: 6) {
                Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.headline)
                Text(record.imagePath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let extractedText = record.extractedText, !extractedText.isEmpty {
                    Text(extractedText)
                        .font(.body)
                        .lineLimit(3)
                }
                if let uploadedRemotePath = record.uploadedRemotePath, !uploadedRemotePath.isEmpty {
                    Text(uploadedRemotePath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let errorMessage = record.errorMessage, !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(3)
                }
                Text(record.uploadStatus.rawValue)
                    .font(.caption)
            }
            .padding(.vertical, 4)
        }
        .frame(minWidth: 520, minHeight: 320)
    }
}
