import SwiftUI

struct OnboardingView: View {
    @ObservedObject var viewModel: OnboardingViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.tint)
                    .frame(width: 44, height: 44)
                    .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 6) {
                    Text("Welcome to Pictora")
                        .font(.largeTitle.weight(.bold))

                    Text("Grant Screen Recording once so Pictora can capture the screen, extract text, and save images from the menu bar.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            PermissionStatusCard(permissionGranted: viewModel.permissionGranted)

            VStack(alignment: .leading, spacing: 10) {
                if viewModel.permissionGranted {
                    Text("Permission detected. Pictora is ready.")
                        .foregroundStyle(.green)
                        .font(.callout.weight(.medium))
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Text("If macOS asks for a restart after granting access, reopen Pictora. If no prompt appears, open System Settings from here.")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 10) {
                if viewModel.isRequesting {
                    ProgressView()
                        .controlSize(.regular)
                    Text("Requesting permission…")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                } else {
                    Button {
                        viewModel.requestPermission()
                    } label: {
                        Label("Grant Access", systemImage: "checkmark.shield")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.permissionGranted)

                    Button {
                        viewModel.checkPermissionAgain()
                    } label: {
                        Label("Check Again", systemImage: "arrow.clockwise")
                    }
                    .disabled(viewModel.permissionGranted)

                    Button {
                        viewModel.openSystemSettings()
                    } label: {
                        Label("System Settings", systemImage: "gearshape")
                    }
                    .disabled(viewModel.permissionGranted)
                }
            }

            if viewModel.permissionGranted {
                Text("Close this window or open settings from the menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(28)
        .frame(width: 580)
        .frame(minHeight: 360)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: viewModel.permissionGranted)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            viewModel.checkPermissionAgain()
        }
    }
}

private struct PermissionStatusCard: View {
    let permissionGranted: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: permissionGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(permissionGranted ? .green : .orange)
                .symbolEffect(.bounce, value: permissionGranted)
                .accessibilityLabel("Screen recording permission status")

            VStack(alignment: .leading, spacing: 3) {
                Text("Screen Recording")
                    .font(.headline)

                Text(permissionGranted ? "Access granted" : "Required before capture can start")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(permissionGranted ? "Ready" : "Required")
                .font(.caption.weight(.semibold))
                .foregroundStyle(permissionGranted ? .green : .orange)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background((permissionGranted ? Color.green : Color.orange).opacity(0.12), in: Capsule())
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor).opacity(0.55))
        }
    }
}
