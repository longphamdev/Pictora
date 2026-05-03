import SwiftUI

struct OnboardingView: View {
    @ObservedObject var viewModel: OnboardingViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome to Pictora")
                .font(.largeTitle)
                .bold()

            Text("Pictora needs Screen Recording permission before you can capture a region of the screen.")
                .font(.body)

            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield.fill")
                    .foregroundStyle(viewModel.permissionGranted ? .green : .secondary)
                    .font(.system(size: 18))
                    .accessibilityLabel("Screen recording permission status")
                    .symbolEffect(.bounce, value: viewModel.permissionGranted)

                Text("Required: Screen Recording")
                    .font(.subheadline)
                    .foregroundStyle(viewModel.permissionGranted ? .green : .primary)
            }
            .font(.subheadline)

            if viewModel.permissionGranted {
                Text("Screen Recording access is granted. You can continue.")
                    .foregroundStyle(.green)
                    .font(.body)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Text("Grant Screen Recording access once, then reopen Pictora if macOS asks you to restart the app. If the prompt does not appear, use the buttons below.")
                    .foregroundStyle(.secondary)
                    .font(.body)
            }

            HStack {
                if viewModel.isRequesting {
                    ProgressView()
                        .controlSize(.regular)
                    Text("Requesting permission…")
                        .foregroundStyle(.secondary)
                        .font(.body)
                } else {
                    Button("Grant Screen Recording Access") {
                        viewModel.requestPermission()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.permissionGranted)

                    Button("I've Granted Access") {
                        viewModel.checkPermissionAgain()
                    }
                    .disabled(viewModel.permissionGranted)
                }
            }

            if viewModel.permissionGranted {
                Text("Permission detected. Close this window or continue using Pictora.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(24)
        .frame(width: 520, height: 320)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: viewModel.permissionGranted)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            viewModel.checkPermissionAgain()
        }
    }
}
