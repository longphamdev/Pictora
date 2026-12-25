import AppKit
import CoreText

struct AnnotationTextLayout {

    struct Metrics: Equatable {
        let size: CGSize
        let lineHeight: CGFloat
        let ascent: CGFloat
        let descent: CGFloat
        let lineOrigins: [CGPoint]
    }

    static func metrics(text: String, fontSize: CGFloat) -> Metrics {
        let lines = normalize(text).split(separator: "\n", omittingEmptySubsequences: false)
        let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil) ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)

        let ascent = CTFontGetAscent(font)
        let descent = CTFontGetDescent(font)
        let leading = CTFontGetLeading(font)
        let lineHeight = ceil(ascent + descent + leading)

        var maxWidth: CGFloat = 0
        var lineOrigins: [CGPoint] = []
        var yOffset: CGFloat = 0

        for line in lines {
            let chars = Array(line.utf16)
            let cfStr = CFStringCreateWithCharacters(nil, chars, chars.count) ?? "" as CFString
            let attrStr = CFAttributedStringCreate(nil, cfStr, [kCTFontAttributeName: font] as CFDictionary)
            let ctLine = CTLineCreateWithAttributedString(attrStr!)
            var lineAscent: CGFloat = 0
            var lineDescent: CGFloat = 0
            var lineLeading: CGFloat = 0
            let lineWidth = CTLineGetTypographicBounds(ctLine, &lineAscent, &lineDescent, &lineLeading)
            maxWidth = max(maxWidth, CGFloat(lineWidth))
            lineOrigins.append(CGPoint(x: 0, y: yOffset))
            yOffset += lineHeight
        }

        return Metrics(
            size: CGSize(width: maxWidth, height: max(0, yOffset)),
            lineHeight: lineHeight,
            ascent: ascent,
            descent: descent,
            lineOrigins: lineOrigins
        )
    }

    static func draw(text: String, origin: CGPoint, fontSize: CGFloat, color: CGColor, in context: CGContext) {
        let lines = normalize(text).split(separator: "\n", omittingEmptySubsequences: false)
        let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil) ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)

        let ascent = CTFontGetAscent(font)
        let descent = CTFontGetDescent(font)
        let leading = CTFontGetLeading(font)
        let lineHeight = ceil(ascent + descent + leading)

        context.saveGState()
        context.setFillColor(color)
        context.translateBy(x: origin.x, y: origin.y)
        // Mark coordinates are drawn in a y-down context. Flip locally so CoreText
        // draws upright glyphs with the first line starting at origin.
        context.scaleBy(x: 1, y: -1)

        var yOffset: CGFloat = 0
        for line in lines {
            let chars = Array(line.utf16)
            let cfStr = CFStringCreateWithCharacters(nil, chars, chars.count) ?? "" as CFString
            let attrStr = CFAttributedStringCreate(nil, cfStr, [
                kCTFontAttributeName: font,
                kCTForegroundColorAttributeName: color
            ] as CFDictionary)
            let ctLine = CTLineCreateWithAttributedString(attrStr!)

            context.saveGState()
            context.textMatrix = CGAffineTransform.identity
            context.textPosition = CGPoint(x: 0, y: -(yOffset + ascent))
            CTLineDraw(ctLine, context)
            context.restoreGState()

            yOffset += lineHeight
        }

        context.restoreGState()
    }

    private static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
}
