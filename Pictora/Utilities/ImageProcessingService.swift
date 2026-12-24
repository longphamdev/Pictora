import AppKit
import Foundation

final class ImageProcessingService {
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