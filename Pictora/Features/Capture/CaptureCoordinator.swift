import AppKit
import Foundation

@MainActor
final class CaptureCoordinator {
    private let permissionService = ScreenRecordingPermissionService()
    private let preferences: AppPreferences
    private let historyStore: CaptureHistoryStore
    private let captureService: ScreenCaptureService
    private let storageService: LocalStorageService
    private let ocrService: TextRecognitionService
    let clipboardService: ClipboardService
    private let uploadService: RcloneUploadService
    private let notificationService: UserNotificationService
    private let aiAnswerService: AIAnswerService
    private let aiAnswerOverlayController: AIAnswerOverlayController

    init(
        preferences: AppPreferences,
        historyStore: CaptureHistoryStore,
        captureService: ScreenCaptureService,
        storageService: LocalStorageService,
        ocrService: TextRecognitionService,
        clipboardService: ClipboardService,
        uploadService: RcloneUploadService,
        notificationService: UserNotificationService,
        aiAnswerService: AIAnswerService,
        aiAnswerOverlayController: AIAnswerOverlayController
    ) {
        self.preferences = preferences
        self.historyStore = historyStore
        self.captureService = captureService
        self.storageService = storageService
        self.ocrService = ocrService
        self.clipboardService = clipboardService
        self.uploadService = uploadService
        self.notificationService = notificationService
        self.aiAnswerService = aiAnswerService
        self.aiAnswerOverlayController = aiAnswerOverlayController
    }

    func capture(kind: CaptureKind) async {
        guard permissionService.currentStatus() == .granted else {
            await MainActor.run {
                historyStore.add(
                    CaptureRecord(
                        imagePath: "Capture blocked",
                        extractedText: nil,
                        uploadedRemotePath: nil,
                        uploadStatus: .failed,
                        errorMessage: "Screen Recording permission is required before capture can be used."
                    )
                )
            }
            return
        }

        let originalClipboardMode = preferences.clipboardMode

        do {
            let image = try await captureService.captureImage(kind: kind)
            let result = try await storageService.save(image: image, directoryPath: preferences.localSaveDirectory)
            let imageURL = result.url
            let thumbnailURL = result.thumbnailURL

            if preferences.notificationsEnabled {
                notificationService.notifyCaptureSaved(localPath: imageURL.path)
            }

            if preferences.aiAnswerModeEnabled {
                await MainActor.run {
                    aiAnswerOverlayController.setState(.processing)
                }

                let extractedText = try await handleClipboardOutput(image: image, mode: originalClipboardMode)

                do {
                    let answer = try await aiAnswerService.answer(
                        ocrText: extractedText ?? "",
                        image: image,
                        configuration: AIAnswerConfiguration(
                            baseURL: preferences.aiAnswerBaseURL,
                            model: preferences.aiAnswerModel,
                            systemPrompt: preferences.aiAnswerSystemPrompt,
                            apiKey: preferences.aiAnswerAPIKey
                        )
                    )
                    await MainActor.run {
                        aiAnswerOverlayController.setState(.answerReady(answer))
                    }
                } catch {
                    await MainActor.run {
                        aiAnswerOverlayController.setState(.error("Failed to get answer"))
                    }
                }

                let uploadOutcome = await handleUploadIfNeeded(fileURL: imageURL)
                await MainActor.run {
                    historyStore.add(
                        CaptureRecord(
                            imagePath: imageURL.path,
                            thumbnailPath: thumbnailURL.path,
                            extractedText: preferences.storeExtractedTextInHistory ? extractedText : nil,
                            uploadedRemotePath: uploadOutcome.remotePath,
                            uploadStatus: uploadOutcome.status,
                            errorMessage: uploadOutcome.errorMessage,
                            captureMode: originalClipboardMode
                        )
                    )
                }
            } else {
                let extractedText = try await handleClipboardOutput(image: image, mode: originalClipboardMode)
                let uploadOutcome = await handleUploadIfNeeded(fileURL: imageURL)

                await MainActor.run {
                    historyStore.add(
                        CaptureRecord(
                            imagePath: imageURL.path,
                            thumbnailPath: thumbnailURL.path,
                            extractedText: preferences.storeExtractedTextInHistory ? extractedText : nil,
                            uploadedRemotePath: uploadOutcome.remotePath,
                            uploadStatus: uploadOutcome.status,
                            errorMessage: uploadOutcome.errorMessage,
                            captureMode: originalClipboardMode
                        )
                    )
                }
            }
        } catch {
            await MainActor.run {
                historyStore.add(
                    CaptureRecord(
                        imagePath: "Capture failed",
                        extractedText: nil,
                        uploadedRemotePath: nil,
                        uploadStatus: .failed,
                        errorMessage: error.localizedDescription
                    )
                )
            }
        }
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
        case .image:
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