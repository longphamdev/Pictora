import SwiftUI

struct HistoryView: View {
    @ObservedObject var historyStore: CaptureHistoryStore

    private let columns = [
        GridItem(.adaptive(minimum: 148, maximum: 180), spacing: 14)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            Divider()

            Group {
                if historyStore.records.isEmpty {
                    emptyState
                } else {
                    captureGrid
                }
            }
        }
        .frame(minWidth: 620, minHeight: 420)
        .animation(.easeInOut, value: historyStore.records.count)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Label("History", systemImage: "clock.arrow.circlepath")
                .font(.title3.weight(.semibold))

            Spacer()

            Text("\(historyStore.records.count) capture\(historyStore.records.count == 1 ? "" : "s")")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.quaternary, in: Capsule())
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var captureGrid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(historyStore.records) { record in
                    HistoryCardView(record: record)
                }
            }
            .padding(18)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(.secondary)

            VStack(spacing: 4) {
                Text("No captures yet")
                    .font(.headline)
                Text("Capture a region or full screen to start building your visual history.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct HistoryCardView: View {
    let record: CaptureRecord
    @State private var thumbnailImage: NSImage?
    @State private var loadFailed: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            thumbnailView
                .frame(height: 108)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(alignment: .topTrailing) {
                    statusBadge
                        .padding(7)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: .separatorColor).opacity(0.5))
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                if let extractedText = record.extractedText, !extractedText.isEmpty {
                    Text(extractedText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                } else {
                    Text(record.uploadStatus.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor).opacity(0.45))
        }
        .task(id: record.id) {
            await loadThumbnail()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(record.createdAt.formatted(date: .abbreviated, time: .shortened)) - \(record.uploadStatus.displayName)")
    }

    @ViewBuilder
    private var thumbnailView: some View {
        if let thumbnailImage {
            Image(nsImage: thumbnailImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else if loadFailed {
            Rectangle()
                .fill(Color.gray.opacity(0.16))
                .overlay {
                    VStack(spacing: 6) {
                        Image(systemName: "photo")
                            .font(.title3)
                        Text("Preview unavailable")
                            .font(.caption2)
                    }
                    .foregroundStyle(.secondary)
                }
        } else {
            Rectangle()
                .fill(Color.gray.opacity(0.1))
                .overlay(ProgressView().scaleEffect(0.65))
        }
    }

    private var statusBadge: some View {
        Label(record.uploadStatus.displayName, systemImage: record.uploadStatus.displayIcon)
            .labelStyle(.iconOnly)
            .font(.caption.weight(.semibold))
            .foregroundStyle(record.uploadStatus.displayColor)
            .padding(6)
            .background(.regularMaterial, in: Circle())
            .help(record.uploadStatus.displayName)
    }

    private func loadThumbnail() async {
        let path = record.thumbnailPath ?? record.imagePath
        guard FileManager.default.fileExists(atPath: path) else {
            await MainActor.run {
                self.loadFailed = true
            }
            return
        }
        let image = await Task.detached(priority: .utility) {
            NSImage(contentsOfFile: path)
        }.value
        await MainActor.run {
            self.thumbnailImage = image
            if image == nil { self.loadFailed = true }
        }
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

    var displayIcon: String {
        switch self {
        case .notStarted: return "clock"
        case .uploaded: return "checkmark.icloud.fill"
        case .failed: return "exclamationmark.icloud.fill"
        case .skipped: return "minus.circle.fill"
        }
    }
}
