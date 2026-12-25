import AppKit
import Foundation
import ImageIO

enum PhotoDecodingError: LocalizedError {
    case unreadablePhoto

    var errorDescription: String? {
        switch self {
        case .unreadablePhoto:
            return "The captured photo could not be read."
        }
    }
}

final class PhotoDecoder {
    func loadImage(from data: Data) async throws -> NSImage {
        try await Task.detached(priority: .userInitiated) {
            try self.decodeImage(data: data)
        }.value
    }

    func decodeImage(data: Data) throws -> NSImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw PhotoDecodingError.unreadablePhoto
        }
        let imageCount = CGImageSourceGetCount(source)
        guard imageCount > 0 else {
            throw PhotoDecodingError.unreadablePhoto
        }

        // HEIF files can contain auxiliary images and JPEG files can contain embedded
        // images. ImageIO exposes the file's primary image index (zero for non-HEIF formats);
        // use that image and let the orientation transform produce an upright result.
        let primaryIndex = CGImageSourceGetPrimaryImageIndex(source)
        guard primaryIndex < imageCount else {
            throw PhotoDecodingError.unreadablePhoto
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
            throw PhotoDecodingError.unreadablePhoto
        }
        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
    }
}
