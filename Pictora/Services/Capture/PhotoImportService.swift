import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PhotoImportPayload {
    case data(Data)
    case fileURL(URL)
}

enum PhotoImportError: LocalizedError {
    case unsupportedPasteboardTypes
    case unreadableImage

    var errorDescription: String? {
        switch self {
        case .unsupportedPasteboardTypes:
            return "The pasteboard does not contain a supported image."
        case .unreadableImage:
            return "The imported photo could not be read."
        }
    }
}

final class PhotoImportService {
    static let supportedDataTypes: [NSPasteboard.PasteboardType] = [
        .tiff,
        .png,
        NSPasteboard.PasteboardType("public.jpeg"),
        NSPasteboard.PasteboardType("public.heic"),
        NSPasteboard.PasteboardType("public.heif")
    ]

    func supports(returnType: NSPasteboard.PasteboardType?) -> Bool {
        guard let returnType else { return false }
        if NSImage.imageTypes.contains(returnType.rawValue) {
            return true
        }
        return UTType(returnType.rawValue)?.conforms(to: .image) ?? false
    }

    func canRead(from pasteboard: NSPasteboard) -> Bool {
        let types = pasteboard.types ?? []
        if types.contains(.fileURL) {
            return true
        }
        return types.contains { type in
            Self.supportedDataTypes.contains(type)
                || NSImage.imageTypes.contains(type.rawValue)
                || (UTType(type.rawValue)?.conforms(to: .image) ?? false)
        }
    }

    func readPayload(from pasteboard: NSPasteboard) throws -> PhotoImportPayload {
        let types = pasteboard.types ?? []

        if types.contains(.fileURL) {
            if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
               let url = urls.first {
                return .fileURL(url)
            }
            if let urlString = pasteboard.string(forType: .fileURL),
               let url = URL(string: urlString) {
                return .fileURL(url)
            }
            throw PhotoImportError.unreadableImage
        }

        let imageTypes = types.filter { type in
            Self.supportedDataTypes.contains(type)
                || NSImage.imageTypes.contains(type.rawValue)
                || (UTType(type.rawValue)?.conforms(to: .image) ?? false)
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
            let data: Data
            switch payload {
            case .data(let payloadData):
                data = payloadData
            case .fileURL(let url):
                do {
                    data = try Data(contentsOf: url)
                } catch {
                    throw PhotoImportError.unreadableImage
                }
            }
            return try self.decodeImage(data: data)
        }.value
    }

    func decodeImage(data: Data) throws -> NSImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw PhotoImportError.unreadableImage
        }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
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

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw PhotoImportError.unreadableImage
        }
        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
    }
}
