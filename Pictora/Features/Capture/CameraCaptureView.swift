import AppKit
import SwiftUI

private struct CameraPreviewRepresentable: NSViewRepresentable {
    let previewView: NSView

    func makeNSView(context: Context) -> NSView {
        previewView
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct CameraCaptureView: View {
    @ObservedObject var model: CameraCaptureController

    var body: some View {
        VStack(spacing: 12) {
            if model.permissionState == .denied || model.permissionState == .restricted {
                permissionDeniedView
            } else if model.permissionState == .requesting || model.permissionState == .notDetermined {
                VStack(spacing: 14) {
                    ProgressView()
                    Text(model.statusMessage ?? "Waiting for camera permission…")
                        .multilineTextAlignment(.center)
                    Button("Cancel") {
                        model.cancel()
                    }
                    .keyboardShortcut(.cancelAction)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                cameraView
            }
        }
        .padding(16)
        .frame(minWidth: 560, minHeight: 420)
    }

    private var permissionDeniedView: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.slash")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text(model.statusMessage ?? "Camera access is not available.")
                .multilineTextAlignment(.center)
            HStack {
                Button("Open System Settings") {
                    model.openSystemSettings()
                }
                Button("Check Again") {
                    model.checkPermissionAgain()
                }
            }
            Button("Cancel") {
                model.cancel()
            }
            .keyboardShortcut(.cancelAction)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cameraView: some View {
        VStack(spacing: 12) {
            ZStack {
                CameraPreviewRepresentable(previewView: model.previewView)
                    .frame(minWidth: 480, minHeight: 300)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                if model.statusMessage != nil && !model.isCapturing {
                    Text(model.statusMessage ?? "")
                        .multilineTextAlignment(.center)
                        .padding(10)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .padding()
                }
            }

            Picker(
                "Camera",
                selection: Binding(
                    get: { model.selectedDeviceID },
                    set: { id in
                        if let id {
                            model.selectDevice(id: id)
                        }
                    }
                )
            ) {
                ForEach(model.devices) { device in
                    Text(device.name).tag(Optional(device.id))
                }
            }
            .disabled(model.isCapturing || model.devices.isEmpty)

            HStack {
                Button("Cancel") {
                    model.cancel()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(model.isCapturing ? "Taking Photo…" : "Take Photo") {
                    model.capture()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canCapture)
            }
        }
    }
}
