import AppKit
import Foundation

@MainActor
final class CaptureCoordinator {
    private let permissionService: ScreenRecordingPermissionProviding
    private let preferences: AppPreferences
    private let historyStore: CaptureHistoryStore
    private let captureService: ScreenCapturing
    private let storageService: LocalStorageService
    private let ocrService: TextRecognizing
    let clipboardService: ClipboardService
    private let uploadService: RcloneUploadService
    private let notificationService: CaptureNotificationSending

    init(
        preferences: AppPreferences,
        historyStore: CaptureHistoryStore,
        captureService: ScreenCapturing,
        storageService: LocalStorageService,
        ocrService: TextRecognizing,
        clipboardService: ClipboardService,
        uploadService: RcloneUploadService,
        notificationService: CaptureNotificationSending,
        permissionService: ScreenRecordingPermissionProviding? = nil
    ) {
        self.permissionService = permissionService ?? ScreenRecordingPermissionService()
        self.preferences = preferences
        self.historyStore = historyStore
        self.captureService = captureService
        self.storageService = storageService
        self.ocrService = ocrService
        self.clipboardService = clipboardService
        self.uploadService = uploadService
        self.notificationService = notificationService
    }

    var currentClipboardMode: CaptureClipboardMode {
        preferences.clipboardMode
    }

    func capture(kind: CaptureKind) async {
        guard permissionService.currentStatus() == .granted else {
            historyStore.add(
                CaptureRecord(
                    imagePath: "Capture blocked",
                    extractedText: nil,
                    uploadedRemotePath: nil,
                    uploadStatus: .failed,
                    errorMessage: "Screen Recording permission is required before capture can be used."
                )
            )
            return
        }

        let originalClipboardMode = preferences.clipboardMode

        do {
            let image = try await captureService.captureImage(kind: kind)
            await processCapturedImage(image, clipboardMode: originalClipboardMode)
        } catch {
            recordCaptureFailure(error: error)
        }
    }

    func capturePhoto(
        payload: PhotoImportPayload,
        clipboardMode: CaptureClipboardMode,
        importService: PhotoImportService
    ) async {
        do {
            let image = try await importService.loadImage(from: payload)
            await processCapturedImage(image, clipboardMode: clipboardMode)
        } catch {
            recordCaptureFailure(error: error)
        }
    }

    func capturePhotoFailed(error: Error) async {
        recordCaptureFailure(error: error)
    }

    private func processCapturedImage(_ image: NSImage, clipboardMode: CaptureClipboardMode) async {
        do {
            let result = try await storageService.save(image: image, directoryPath: preferences.localSaveDirectory)
            let imageURL = result.url
            let thumbnailURL = result.thumbnailURL

            if preferences.notificationsEnabled {
                notificationService.notifyCaptureSaved(localPath: imageURL.path)
            }

            let extractedText = try await handleClipboardOutput(image: image, mode: clipboardMode)
            let uploadOutcome = await handleUploadIfNeeded(fileURL: imageURL)

            await MainActor.run {
                historyStore.add(
                    CaptureRecord(
                        imagePath: imageURL.path,
                        thumbnailPath: thumbnailURL?.path,
                        extractedText: preferences.storeExtractedTextInHistory ? extractedText : nil,
                        uploadedRemotePath: uploadOutcome.remotePath,
                        uploadStatus: uploadOutcome.status,
                        errorMessage: uploadOutcome.errorMessage,
                        captureMode: clipboardMode
                    )
                )
            }
        } catch {
            recordCaptureFailure(error: error)
        }
    }

    private func recordCaptureFailure(error: Error) {
        recordCaptureFailure(errorMessage: error.localizedDescription)
    }

    private func recordCaptureFailure(errorMessage: String) {
        historyStore.add(
            CaptureRecord(
                imagePath: "Capture failed",
                extractedText: nil,
                uploadedRemotePath: nil,
                uploadStatus: .failed,
                errorMessage: errorMessage
            )
        )
    }

    private func handleClipboardOutput(image: NSImage, mode: CaptureClipboardMode) async throws -> String? {
        switch mode {
        case .ocrText:
            let text = try await ocrService.recognizeText(in: image)
            guard !text.isEmpty else {
                return nil
            }
            clipboardService.copy(text: text)
            return text
        case .image, .camera:
            clipboardService.copy(image: image)
            return nil
        }
    }

    private func handleUploadIfNeeded(fileURL: URL) async -> UploadOutcome {
        guard preferences.shouldUploadToCloud else {
            return UploadOutcome(status: .skipped, remotePath: nil, errorMessage: nil)
        }

        do {
            let result = try await uploadService.upload(
                fileURL: fileURL,
                executablePath: preferences.rcloneExecutablePath,
                configPath: preferences.rcloneConfigPath,
                remotePath: preferences.rcloneRemotePath
            )
            if preferences.notificationsEnabled {
                notificationService.notifyUploadSuccess(fileName: fileURL.lastPathComponent, remotePath: result.remotePath)
            }
            return UploadOutcome(status: .uploaded, remotePath: result.remotePath, errorMessage: nil)
        } catch {
            if preferences.notificationsEnabled {
                notificationService.notifyUploadFailure(
                    fileName: fileURL.lastPathComponent,
                    errorMessage: error.localizedDescription
                )
            }
            return UploadOutcome(status: .failed, remotePath: nil, errorMessage: error.localizedDescription)
        }
    }
}

private struct UploadOutcome {
    let status: Pictora.UploadStatus
    let remotePath: String?
    let errorMessage: String?
}
