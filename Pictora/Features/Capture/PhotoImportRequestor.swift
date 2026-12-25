import AppKit
import Foundation

@MainActor
final class PhotoImportRequestor: NSResponder, NSServicesMenuRequestor {
    private let coordinator: CaptureCoordinator
    private let importService: PhotoImportService

    init(coordinator: CaptureCoordinator, importService: PhotoImportService) {
        self.coordinator = coordinator
        self.importService = importService
        super.init()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func validRequestor(
        forSendType sendType: NSPasteboard.PasteboardType?,
        returnType: NSPasteboard.PasteboardType?
    ) -> Any? {
        if importService.supports(returnType: returnType) {
            return self
        }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    func readSelection(from pasteboard: NSPasteboard) -> Bool {
        guard importService.canRead(from: pasteboard) else {
            return false
        }

        let payloadResult: Result<PhotoImportPayload, Error>
        do {
            payloadResult = .success(try importService.readPayload(from: pasteboard))
        } catch {
            payloadResult = .failure(error)
        }

        Task { [coordinator, importService] in
            switch payloadResult {
            case .success(let payload):
                await coordinator.capturePhoto(payload: payload, importService: importService)
            case .failure(let error):
                await coordinator.capturePhotoFailed(error: error)
            }
        }
        return true
    }

    func handleSelection(from pasteboard: NSPasteboard) async -> Bool {
        guard importService.canRead(from: pasteboard) else {
            return false
        }
        do {
            let payload = try importService.readPayload(from: pasteboard)
            await coordinator.capturePhoto(payload: payload, importService: importService)
        } catch {
            await coordinator.capturePhotoFailed(error: error)
        }
        return true
    }
}
