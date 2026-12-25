import SwiftUI

struct AnnotationSettingsPane: View {
    @ObservedObject var coordinator: AnnotationCoordinator
    let onOpenEditor: () -> Void

    var body: some View {
        Form {
            Section {
                switch coordinator.availability {
                case .ready(let record):
                    readyView(record: record)
                case .noCaptures:
                    emptyState(icon: "camera.viewfinder", title: "No captures yet", message: "Capture an image first, then return here to annotate it.")
                case .noImageModeCapture:
                    emptyState(icon: "doc.text", title: "Not available", message: "Annotation is only available for captures originally made in Image or Camera mode. Switch the Capture Mode in Capture settings.")
                case .sourceUnavailable:
                    emptyState(icon: "photo.slash", title: "File unavailable", message: "The latest eligible capture file was moved or deleted. A new capture will restore access.")
                case .sourceUnreadable:
                    emptyState(icon: "exclamationmark.triangle", title: "Cannot read file", message: "The latest eligible capture cannot be decoded. It may be corrupted.")
                }
            } header: {
                Label("Eligible Capture", systemImage: "photo.on.rectangle")
            } footer: {
                Text("Only the most recent successful Image or Camera capture in this session can be annotated.")
            }

            if let path = coordinator.lastExportPath {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Export successful")
                                .font(.caption.weight(.semibold))
                            Text(URL(fileURLWithPath: path).lastPathComponent)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                } header: {
                    Label("Last Export", systemImage: "square.and.arrow.down")
                }
            }

            if let error = coordinator.lastExportError {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(error)
                            .font(.caption)
                    }
                } header: {
                    Label("Export Error", systemImage: "exclamationmark.circle")
                }
            }
        }
        .settingsPane()
        .onAppear {
            coordinator.refreshAvailability()
        }
    }

    @ViewBuilder
    private func readyView(record: CaptureRecord) -> some View {
        HStack(spacing: 14) {
            thumbnailView(for: record)
                .frame(width: 80, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(nsColor: .separatorColor).opacity(0.5))
                )

            VStack(alignment: .leading, spacing: 4) {
                Text("Ready to annotate")
                    .font(.callout.weight(.semibold))
                Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(URL(fileURLWithPath: record.imagePath).lastPathComponent)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Button("Open Annotation Editor") {
                    onOpenEditor()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .padding(.top, 4)
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func thumbnailView(for record: CaptureRecord) -> some View {
        let path = record.thumbnailPath ?? record.imagePath
        if let image = NSImage(contentsOfFile: (path as NSString).expandingTildeInPath) {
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

    private func emptyState(icon: String, title: String, message: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.callout.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.vertical, 8)
    }
}
