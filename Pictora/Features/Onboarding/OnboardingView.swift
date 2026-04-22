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

            VStack(alignment: .leading, spacing: 8) {
                Label("Required: Screen Recording", systemImage: "checkmark.shield")
            }
            .font(.subheadline)

            if viewModel.permissionGranted {
                Text("Screen Recording access is granted. You can continue.")
                    .foregroundStyle(.green)
            } else {
                Text("Grant Screen Recording access once, then reopen Pictora if macOS asks you to restart the app. If the prompt does not appear, use the buttons below.")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Grant Screen Recording Access") {
                    viewModel.requestPermission()
                }
                .buttonStyle(.borderedProminent)

                Button("I've Granted Access") {
                    viewModel.checkPermissionAgain()
                }
            }

            if viewModel.permissionGranted {
                Text("Permission detected. Close this window or continue using Pictora.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 520, height: 320)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            viewModel.checkPermissionAgain()
        }
    }
}
