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
    let onCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("AI Answer")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)

            Divider()

            switch state {
            case .idle:
                Text("Ready — capture a screen area to get an AI answer.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)

            case .processing:
                HStack(spacing: 8) {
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
                        .font(.system(size: 13))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 250)

            case .copied:
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Answer copied to clipboard!")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                }
                .padding(.vertical, 4)

            case .error(let message):
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                }
                .padding(.vertical, 4)
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.95))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 4)
        .onTapGesture {
            if case .answerReady = state {
                onCopy()
            }
        }
    }
}
