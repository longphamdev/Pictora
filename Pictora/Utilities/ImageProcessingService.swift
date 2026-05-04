import AppKit
import Foundation

final class ImageProcessingService {
    private static let aiMaxDimension: CGFloat = 1024
    private static let aiJpegQuality: CGFloat = 0.72

    func jpegData(for image: NSImage, maxDimension: CGFloat = 1024, quality: CGFloat = 0.72) -> Data? {
        guard let downsampled = downsample(image, maxDimension: maxDimension) else {
            return nil
        }
        guard let cgImage = downsampled.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
        return bitmapRep.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }

    func downsample(_ image: NSImage, maxDimension: CGFloat) -> NSImage? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let originalWidth = CGFloat(cgImage.width)
        let originalHeight = CGFloat(cgImage.height)
        let scale: CGFloat
        if originalWidth > originalHeight {
            scale = maxDimension / originalWidth
        } else {
            scale = maxDimension / originalHeight
        }
        if scale >= 1.0 {
            return image
        }
        let newWidth = Int(originalWidth * scale)
        let newHeight = Int(originalHeight * scale)
        guard let context = CGContext(
            data: nil,
            width: newWidth,
            height: newHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: newWidth, height: newHeight))
        guard let resizedCGImage = context.makeImage() else {
            return nil
        }
        return NSImage(cgImage: resizedCGImage, size: NSSize(width: newWidth, height: newHeight))
    }

    func thumbnailData(for image: NSImage, size: CGSize = CGSize(width: 160, height: 120)) -> Data? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let scale: CGFloat
        if CGFloat(cgImage.width) > CGFloat(cgImage.height) {
            scale = size.width / CGFloat(cgImage.width)
        } else {
            scale = size.height / CGFloat(cgImage.height)
        }
        let newWidth = Int(CGFloat(cgImage.width) * scale)
        let newHeight = Int(CGFloat(cgImage.height) * scale)
        guard let context = CGContext(
            data: nil,
            width: newWidth,
            height: newHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: newWidth, height: newHeight))
        guard let resizedCGImage = context.makeImage() else {
            return nil
        }
        let bitmapRep = NSBitmapImageRep(cgImage: resizedCGImage)
        return bitmapRep.representation(using: .jpeg, properties: [.compressionFactor: 0.65])
    }
}

extension NSImage {
    var pngData: Data? {
        guard let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
        return bitmapRep.representation(using: .png, properties: [:])
    }
}