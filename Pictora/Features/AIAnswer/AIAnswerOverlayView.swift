import SwiftUI

enum AIAnswerOverlayState: Equatable {
    case idle
    case processing
    case answerReady(String)
    case copied
    case error(String)
}

struct AIAnswerOverlayView: View {
    let state: AIAnswerOverlayState
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: state.headerIcon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(state.tint)
                    .frame(width: 24, height: 24)
                    .background(state.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))

                VStack(alignment: .leading, spacing: 1) {
                    Text("AI Answer")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text(state.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button(action: {
                    onClear()
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 14))
                }
                .buttonStyle(.plain)
            }

            Group {
                switch state {
                case .idle:
                    ContentHintView(
                        systemImage: "selection.pin.in.out",
                        title: "Ready",
                        message: "Capture a screen area to get an AI answer."
                    )

                case .processing:
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.regular)
                        Text("Processing with AI…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)

                case .answerReady(let answer):
                    ScrollView {
                        Text(answer)
                            .font(.system(size: 13.5))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.trailing, 4)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .copied:
                    ContentHintView(
                        systemImage: "checkmark.circle.fill",
                        title: "Copied",
                        message: "Answer copied to clipboard."
                    )

                case .error(let message):
                    ContentHintView(
                        systemImage: "exclamationmark.triangle.fill",
                        title: "Could not answer",
                        message: message,
                        tint: .red
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.16), radius: 14, x: 0, y: 8)
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "grip")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary.opacity(0.5))
                .padding(8)
        }
    }
}

private struct ContentHintView: View {
    let systemImage: String
    let title: String
    let message: String
    var tint: Color = .secondary

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(tint)

            Text(title)
                .font(.system(size: 13, weight: .semibold))

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(tint)
                .multilineTextAlignment(.center)
                .lineLimit(4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 12)
    }
}

private extension AIAnswerOverlayState {
    var headerIcon: String {
        switch self {
        case .idle: return "sparkles"
        case .processing: return "wand.and.stars"
        case .answerReady: return "text.bubble"
        case .copied: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    var subtitle: String {
        switch self {
        case .idle: return "Waiting for capture"
        case .processing: return "Working on the selected area"
        case .answerReady: return "Answer ready"
        case .copied: return "Copied to clipboard"
        case .error: return "Needs attention"
        }
    }

    var tint: Color {
        switch self {
        case .idle, .answerReady: return .accentColor
        case .processing: return .blue
        case .copied: return .green
        case .error: return .red
        }
    }
}
