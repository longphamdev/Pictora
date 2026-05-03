import SwiftUI

struct HistoryView: View {
    @ObservedObject var historyStore: CaptureHistoryStore

    private let columns = [
        GridItem(.adaptive(minimum: 80, maximum: 120), spacing: 12)
    ]

    var body: some View {
        Group {
            if historyStore.records.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(historyStore.records) { record in
                            HistoryCardView(record: record)
                        }
                    }
                    .padding()
                }
            }
        }
        .frame(minWidth: 520, minHeight: 320)
        .animation(.easeInOut, value: historyStore.records.count)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.badge.questionmark")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No Captures Yet")
                .font(.headline)
            Text("Capture a region or full screen to see your history here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct HistoryCardView: View {
    let record: CaptureRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if FileManager.default.fileExists(atPath: record.imagePath),
                   let image = NSImage(contentsOfFile: record.imagePath) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Rectangle()
                        .fill(Color.gray.opacity(0.2))
                        .overlay(
                            Image(systemName: "photo")
                                .foregroundStyle(.secondary)
                        )
                }
            }
            .frame(width: 80, height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(record.uploadStatus.displayName)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(record.uploadStatus.displayColor)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(record.createdAt.formatted(date: .abbreviated, time: .shortened)) — \(record.uploadStatus.displayName)")
    }
}

extension UploadStatus {
    var displayName: String {
        switch self {
        case .notStarted: return "Pending"
        case .uploaded: return "Uploaded"
        case .failed: return "Failed"
        case .skipped: return "Skipped"
        }
    }

    var displayColor: Color {
        switch self {
        case .notStarted: return .secondary
        case .uploaded: return .green
        case .failed: return .red
        case .skipped: return .orange
        }
    }
}
