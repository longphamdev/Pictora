import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PhotoImportPayload {
    case data(Data)
}

enum PhotoImportError: LocalizedError {
    case unsupportedPasteboardTypes
    case unreadableImage
    case multiPageDocument(Int)

    var errorDescription: String? {
        switch self {
        case .unsupportedPasteboardTypes:
            return "The pasteboard does not contain a supported image."
        case .unreadableImage:
            return "The imported photo could not be read."
        case .multiPageDocument(let pageCount):
            return "The imported document has \(pageCount) pages; multi-page scans are not supported."
        }
    }
}

final class PhotoImportService {
    // Continuity Camera asks requestors about these image return types (verified from AppKit's
    // SidecarSubmenu): legacy TIFF, JPEG, PDF, and PNG. It does not request public.file-url, so
    // advertising file-url in supports(returnType:) would make Pictora claim unrelated services
    // that return files. File URLs are accepted only as a pasteboard payload in readPayload,
    // because a provider may hand off the captured image as a file after the image request is won.
    static let legacyTIFFType = NSPasteboard.PasteboardType("NeXT TIFF v4.0 pasteboard type")

    static func isImageType(_ type: NSPasteboard.PasteboardType) -> Bool {
        if type == legacyTIFFType {
            return true
        }
        if NSImage.imageTypes.contains(type.rawValue) {
            return true
        }
        return UTType(type.rawValue)?.conforms(to: .image) ?? false
    }

    func supports(returnType: NSPasteboard.PasteboardType?) -> Bool {
        guard let returnType else { return false }
        return Self.isImageType(returnType)
    }

    func canRead(from pasteboard: NSPasteboard) -> Bool {
        let types = pasteboard.types ?? []
        if types.contains(.fileURL) {
            return true
        }
        return types.contains { type in
            Self.isImageType(type)
        }
    }

    func readPayload(from pasteboard: NSPasteboard) throws -> PhotoImportPayload {
        let types = pasteboard.types ?? []

        if types.contains(.fileURL) {
            let url: URL?
            if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
                url = urls.first
            } else if let urlString = pasteboard.string(forType: .fileURL) {
                url = URL(string: urlString)
            } else {
                url = nil
            }
            guard let url else {
                throw PhotoImportError.unreadableImage
            }
            do {
                return .data(try Data(contentsOf: url))
            } catch {
                throw PhotoImportError.unreadableImage
            }
        }

        let imageTypes = types.filter { type in
            Self.isImageType(type)
        }
        for type in imageTypes {
            if let data = pasteboard.data(forType: type) {
                return .data(data)
            }
        }
        if !imageTypes.isEmpty {
            throw PhotoImportError.unreadableImage
        }
        throw PhotoImportError.unsupportedPasteboardTypes
    }

    func loadImage(from payload: PhotoImportPayload) async throws -> NSImage {
        try await Task.detached(priority: .userInitiated) {
            switch payload {
            case .data(let data):
                return try self.decodeImage(data: data)
            }
        }.value
    }

    private static func isMultiPageDocumentContainer(_ source: CGImageSource) -> Bool {
        guard let typeIdentifier = CGImageSourceGetType(source) as String?,
              let type = UTType(typeIdentifier) else {
            return false
        }
        // PDF pages and TIFF pages are document/scan containers. Multi-image JPEG/HEIC/HEIF
        // photos are handled by decoding their primary image instead.
        return type.conforms(to: .pdf) || type.conforms(to: .tiff)
    }

    func decodeImage(data: Data) throws -> NSImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw PhotoImportError.unreadableImage
        }
        let pageCount = CGImageSourceGetCount(source)
        guard pageCount > 0 else {
            throw PhotoImportError.unreadableImage
        }
        if pageCount > 1 && Self.isMultiPageDocumentContainer(source) {
            throw PhotoImportError.multiPageDocument(pageCount)
        }

        // HEIF files can contain auxiliary images, and JPEG files can contain embedded
        // images. ImageIO exposes the file's primary image index (zero for non-HEIF formats);
        // use that image rather than rejecting an otherwise normal photo as a scan.
        let primaryIndex = CGImageSourceGetPrimaryImageIndex(source)
        guard primaryIndex < pageCount else {
            throw PhotoImportError.unreadableImage
        }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, primaryIndex, nil) as? [CFString: Any]
        let pixelWidth = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let pixelHeight = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let maxPixelSize = max(pixelWidth, pixelHeight)

        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if maxPixelSize > 0 {
            options[kCGImageSourceThumbnailMaxPixelSize] = maxPixelSize
        }

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, primaryIndex, options as CFDictionary) else {
            throw PhotoImportError.unreadableImage
        }
        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
    }
}
