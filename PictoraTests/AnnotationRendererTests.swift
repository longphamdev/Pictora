import XCTest
@testable import Pictora

final class AnnotationRendererTests: XCTestCase {
    private let renderer = AnnotationRenderer()

    func testTextRendersUprightAtOriginWithoutCrop() throws {
        let source = makeImage(width: 200, height: 160)
        let document = AnnotationDocument(
            sourcePixelSize: CGSize(width: 200, height: 160),
            cropRect: CGRect(x: 0, y: 0, width: 200, height: 160),
            marks: [
                .text(TextMark(origin: CGPoint(x: 20, y: 20), text: "L", color: .black, fontSize: 60))
            ]
        )

        let output = try renderer.render(source: source, document: document)
        let pixels = Pixels(image: output)
        let ink = try XCTUnwrap(pixels.darkBoundingBox())

        // The glyph starts at the top-left origin, not at the bottom of the image.
        XCTAssertLessThan(abs(ink.minX - 20), 12, "ink should begin at origin.x, got \(ink)")
        XCTAssertLessThan(abs(ink.minY - 20), 20, "ink should begin at origin.y, got \(ink)")
        XCTAssertLessThan(ink.maxX, 100)
        XCTAssertLessThan(ink.maxY, 110)

        // An upright "L" has a narrow stem at the top and a wide foot at the bottom.
        let upperSpan = pixels.darkXSpan(rows: Int(ink.minY)..<Int(ink.midY.rounded(.down)))
        let lowerSpan = pixels.darkXSpan(rows: Int(ink.midY.rounded(.down))..<Int(ink.maxY))
        XCTAssertGreaterThan(lowerSpan, upperSpan * 2, "upright L should be wider at the bottom (\(upperSpan) vs \(lowerSpan))")
    }

    func testMultiLineTextKeepsFirstLineAboveSecond() throws {
        let fontSize: CGFloat = 50
        let origin = CGPoint(x: 20, y: 20)
        let source = makeImage(width: 200, height: 200)
        let document = AnnotationDocument(
            sourcePixelSize: CGSize(width: 200, height: 200),
            cropRect: CGRect(x: 0, y: 0, width: 200, height: 200),
            marks: [
                .text(TextMark(origin: origin, text: "T\nL", color: .black, fontSize: fontSize))
            ]
        )

        let output = try renderer.render(source: source, document: document)
        let pixels = Pixels(image: output)
        let lineHeight = AnnotationTextLayout.metrics(text: "T\nL", fontSize: fontSize).lineHeight
        let firstLineBand = Int(origin.y)..<Int(origin.y + lineHeight)
        let secondLineBand = Int(origin.y + lineHeight)..<Int(origin.y + lineHeight * 2)

        let firstLine = try XCTUnwrap(pixels.darkBoundingBox(in: firstLineBand))
        let secondLine = try XCTUnwrap(pixels.darkBoundingBox(in: secondLineBand))

        // First line is "T": wide bar at the top, narrow stem at the bottom.
        let tUpper = pixels.darkXSpan(rows: Int(firstLine.minY)..<Int(firstLine.midY.rounded(.down)))
        let tLower = pixels.darkXSpan(rows: Int(firstLine.midY.rounded(.down))..<Int(firstLine.maxY))
        XCTAssertGreaterThan(tUpper, tLower * 2, "upright T should be wider at the top (\(tUpper) vs \(tLower))")

        // Second line is "L": narrow stem at the top, wide foot at the bottom.
        let lUpper = pixels.darkXSpan(rows: Int(secondLine.minY)..<Int(secondLine.midY.rounded(.down)))
        let lLower = pixels.darkXSpan(rows: Int(secondLine.midY.rounded(.down))..<Int(secondLine.maxY))
        XCTAssertGreaterThan(lLower, lUpper * 2, "upright L should be wider at the bottom (\(lUpper) vs \(lLower))")
    }

    func testTextPlacesAtOriginWithinCrop() throws {
        let source = makeImage(width: 300, height: 240)
        let cropRect = CGRect(x: 40, y: 30, width: 200, height: 160)
        let document = AnnotationDocument(
            sourcePixelSize: CGSize(width: 300, height: 240),
            cropRect: cropRect,
            marks: [
                .text(TextMark(origin: CGPoint(x: 60, y: 50), text: "L", color: .black, fontSize: 60))
            ]
        )

        let output = try renderer.render(source: source, document: document)
        XCTAssertEqual(output.width, 200)
        XCTAssertEqual(output.height, 160)
        let pixels = Pixels(image: output)
        let ink = try XCTUnwrap(pixels.darkBoundingBox())

        // Source origin (60, 50) relative to crop origin (40, 30) lands at (20, 20).
        XCTAssertLessThan(abs(ink.minX - 20), 12, "ink should appear at cropped origin.x, got \(ink)")
        XCTAssertLessThan(abs(ink.minY - 20), 20, "ink should appear at cropped origin.y, got \(ink)")

        let upperSpan = pixels.darkXSpan(rows: Int(ink.minY)..<Int(ink.midY.rounded(.down)))
        let lowerSpan = pixels.darkXSpan(rows: Int(ink.midY.rounded(.down))..<Int(ink.maxY))
        XCTAssertGreaterThan(lowerSpan, upperSpan * 2, "cropped text should stay upright")
    }

    private func makeImage(width: Int, height: Int) -> CGImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    fileprivate struct Pixels {
        let width: Int
        let height: Int
        let bytes: [UInt8]
        let bytesPerRow: Int

        init(image: CGImage) {
            let pixelWidth = image.width
            let pixelHeight = image.height
            let rowBytes = pixelWidth * 4
            var buffer = [UInt8](repeating: 0, count: rowBytes * pixelHeight)
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
            buffer.withUnsafeMutableBytes { raw in
                let context = CGContext(
                    data: raw.baseAddress,
                    width: pixelWidth,
                    height: pixelHeight,
                    bitsPerComponent: 8,
                    bytesPerRow: rowBytes,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )!
                context.draw(image, in: CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
            }
            self.width = pixelWidth
            self.height = pixelHeight
            self.bytesPerRow = rowBytes
            self.bytes = buffer
        }

        func isDark(x: Int, y: Int) -> Bool {
            let offset = y * bytesPerRow + x * 4
            let luminance = (Int(bytes[offset]) + Int(bytes[offset + 1]) + Int(bytes[offset + 2])) / 3
            return luminance < 128
        }

        func darkBoundingBox(in rows: Range<Int>? = nil) -> CGRect? {
            let rowRange = rows.map { max(0, $0.lowerBound)..<min(height, $0.upperBound) } ?? 0..<height
            var minX = width
            var maxX = -1
            var minY = height
            var maxY = -1
            for y in rowRange {
                for x in 0..<width where isDark(x: x, y: y) {
                    minX = min(minX, x)
                    maxX = max(maxX, x)
                    minY = min(minY, y)
                    maxY = max(maxY, y)
                }
            }
            guard maxX >= minX, maxY >= minY else { return nil }
            return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        }
    }
}

private extension AnnotationRendererTests.Pixels {
    func darkXSpan(rows: Range<Int>) -> Int {
        var minX = Int.max
        var maxX = Int.min
        for y in rows {
            for x in 0..<width where isDark(x: x, y: y) {
                minX = min(minX, x)
                maxX = max(maxX, x)
            }
        }
        return maxX >= minX ? maxX - minX + 1 : 0
    }
}

private extension CGRect {
    var midY: CGFloat { minY + height / 2 }
}
