import Foundation
import CoreGraphics
import CoreText
import Metal

/// Rasterize once at output resolution, then composite on the GPU for each labeled frame.
enum TitleTexture {
    static func make(credits: SongCredits?, cover: CoverArt? = nil, width: Int, height: Int, device: MTLDevice) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw PhantasieError.message("Could not allocate song labels.") }
        let artwork = try LabelArtwork.render(credits: credits, cover: cover, width: width, height: height)
        artwork.pixels.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: width * 4) }
        return texture
    }
}

/// Shared by the editor preview and the Metal exporter; all measurements scale with the output size.
public struct LabelArtwork {
    public let image: CGImage
    /// Everything drawn: the text panel (with cover art) and the QR code, in top-left coordinates.
    public let labelBounds: CGRect
    /// The rule above "Originally by"; nil without an original artist.
    public let ruleBounds: CGRect?
    /// Citation lines after word wrap (at most three); 0 when there is no citation.
    public let citationLineCount: Int
    /// The citation and original-artist lines (not the panel padding).
    public let textBounds: CGRect?
    public let coverBounds: CGRect?
    public let qrBounds: CGRect?
    let pixels: [UInt8]

    public static func render(credits: SongCredits?, width: Int, height: Int) throws -> LabelArtwork {
        try render(credits: credits, cover: nil, width: width, height: height)
    }

    public static func render(credits: SongCredits?, cover: CoverArt?, width: Int, height: Int) throws -> LabelArtwork {
        guard width > 0, height > 0 else { throw PhantasieError.message("Invalid label dimensions.") }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let layout = try LabelLayout.make(credits: credits?.cleaned ?? SongCredits(), cover: cover?.image, width: width, height: height)
        try pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                throw PhantasieError.message("Could not draw song labels.")
            }
            layout?.draw(in: context)
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            throw PhantasieError.message("Could not create the label preview.")
        }
        let frameHeight = CGFloat(height)
        // Layout is in Core Graphics coordinates (origin bottom left); the public bounds use top-left coordinates.
        func topLeft(_ rect: CGRect?) -> CGRect? {
            rect.map { CGRect(x: $0.minX, y: frameHeight - $0.maxY, width: $0.width, height: $0.height) }
        }
        return LabelArtwork(image: image, labelBounds: topLeft(layout?.bounds) ?? .zero, ruleBounds: topLeft(layout?.rule),
            citationLineCount: layout?.citationLineCount ?? 0, textBounds: topLeft(layout?.textBounds),
            coverBounds: topLeft(layout?.cover?.rect), qrBounds: topLeft(layout?.qr?.rect), pixels: pixels)
    }
}

/// Positions for one label, in Core Graphics coordinates (origin at the bottom left).
private struct LabelLayout {
    struct Line {
        let line: CTLine
        let origin: CGPoint
    }
    struct Cover {
        let rect: CGRect
        let image: CGImage
    }
    struct QR {
        let rect: CGRect
        let image: CGImage
        let module: CGFloat
    }
    struct TextBlock {
        var lines: [Line] = []
        var citationLineCount = 0
        var ruleY: CGFloat?
        var top: CGFloat = 0
        var width: CGFloat = 0
        var bounds: CGRect = .null

        mutating func shift(up dy: CGFloat) {
            lines = lines.map { Line(line: $0.line, origin: CGPoint(x: $0.origin.x, y: $0.origin.y + dy)) }
            ruleY = ruleY.map { $0 + dy }
            top += dy
            if !bounds.isNull { bounds = bounds.offsetBy(dx: 0, dy: dy) }
        }
    }
    let bounds: CGRect
    let panel: CGRect
    let rule: CGRect?
    let lines: [Line]
    let citationLineCount: Int
    let textBounds: CGRect?
    let cover: Cover?
    let qr: QR?
    let fontSize: CGFloat
    let capHeight: CGFloat
    let lineHeight: CGFloat
    let quietZone = 4

    func draw(in context: CGContext) {
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.5))
        context.fill(panel)
        if let cover {
            context.saveGState()
            context.clip(to: cover.rect)
            context.interpolationQuality = .high
            // Aspect fill, centre crop.
            let iw = CGFloat(cover.image.width), ih = CGFloat(cover.image.height)
            let scale = max(cover.rect.width / iw, cover.rect.height / ih)
            let drawn = CGRect(x: cover.rect.midX - iw * scale / 2, y: cover.rect.midY - ih * scale / 2, width: iw * scale, height: ih * scale)
            context.draw(cover.image, in: drawn)
            context.restoreGState()
        }
        if let rule {
            context.setFillColor(CGColor(gray: 1, alpha: 0.35))
            context.fill(rule)
        }
        for line in lines {
            context.textPosition = line.origin
            CTLineDraw(line.line, context)
        }
        if let qr {
            // Opaque white quiet zone, then the code at a whole-pixel scale with interpolation off so every module stays crisp.
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(qr.rect)
            context.interpolationQuality = .none
            context.draw(qr.image, in: qr.rect.insetBy(dx: CGFloat(quietZone) * qr.module, dy: CGFloat(quietZone) * qr.module))
        }
    }

    static func make(credits c: SongCredits, cover: CGImage?, width: Int, height: Int) throws -> LabelLayout? {
        let citation = c.citation
        let original = c.originalAttribution
        guard !citation.isEmpty || !original.isEmpty else { return nil }
        let w = CGFloat(width), h = CGFloat(height)
        // Ostrich Sans has a taller cap height per em than the face used before, so size it to match that cap height or larger.
        let capRatio = try LabelFont.capHeightRatio()
        let fontSize = min(w, h) * 0.027 * LabelFont.previousCapHeightRatio / capRatio
        let heavy = try LabelFont.font(.heavy, size: fontSize)
        let medium = try LabelFont.font(.medium, size: fontSize)
        let capHeight = CTFontGetCapHeight(medium)
        let lineHeight = fontSize * 1.3
        let gap = lineHeight * 0.5
        let inset = h * 0.05
        let x0 = w * 0.05
        let coverGap = fontSize * 0.8
        let fit = fontSize * 0.7

        // QR code: lower right, integer module size, about 16% of the shorter side.
        var qr: QR?
        if let payload = c.qrPayload {
            let code = try QRCodeImage.make(payload)
            let quiet = CGFloat(4)
            let total = CGFloat(code.width) + 2 * quiet
            let module = max(1, (min(w, h) * 0.16 / total).rounded())
            let side = module * total
            let right = (w * 0.95).rounded(.down), bottom = (h * 0.05).rounded(.down)
            qr = QR(rect: CGRect(x: right - side, y: bottom, width: side, height: side), image: code, module: module)
        }
        // A tall frame gets a bar across the whole bottom: cover, citation and QR code share one row.
        let portrait = h > w
        // The citation stays left of the QR code, with a gap. Wide frames also keep it inside the 80% text width.
        let widest = w * (portrait ? 0.95 : 0.85)
        let rightLimit = min(widest, qr.map { $0.rect.minX - fontSize } ?? widest)

        func block(textX: CGFloat) -> TextBlock {
            textBlock(c, heavy: heavy, medium: medium, x: textX, maxWidth: max(rightLimit - textX, fontSize * 6), originalString: original,
                metrics: (fontSize, lineHeight, gap, capHeight, inset))
        }
        // Cover art is a square matching the QR code's share of the frame, or taller when the text beside it is taller.
        var side: CGFloat = 0
        var text = block(textX: x0)
        if cover != nil {
            side = (min(w, h) * 0.16).rounded()
            text = block(textX: x0 + side + coverGap)
            if text.top - inset > side {
                side = text.top - inset
                text = block(textX: x0 + side + coverGap)
            }
        }
        // Centre a shorter text block beside the cover, and in the bar beside the QR code too.
        let rowHeight = max(side, portrait ? qr?.rect.height ?? 0 : 0)
        text.shift(up: max(0, (rowHeight - (text.top - inset)) / 2))
        let textX = x0 + (cover == nil ? 0 : side + coverGap)
        let coverCard = cover.map { Cover(rect: CGRect(x: x0, y: inset, width: side, height: side), image: $0) }

        let top = max(text.top, rowHeight > 0 ? inset + rowHeight : 0)
        let vertical = fontSize * 0.5
        let bottom = max(0, inset - vertical)
        let panelLeft = max(0, x0 - fit)
        let panel = CGRect(x: portrait ? 0 : panelLeft, y: bottom, width: portrait ? w : textX + text.width + fit - panelLeft, height: top + vertical - bottom)
        let ruleWidth = portrait ? rightLimit - textX : text.width
        let rule = text.ruleY.map { CGRect(x: textX, y: $0, width: ruleWidth, height: max(1, fontSize * 0.05)) }
        var bounds = panel
        if let qr { bounds = bounds.union(qr.rect) }
        return LabelLayout(bounds: bounds, panel: panel, rule: rule, lines: text.lines, citationLineCount: text.citationLineCount,
            textBounds: text.bounds.isNull ? nil : text.bounds, cover: coverCard, qr: qr,
            fontSize: fontSize, capHeight: capHeight, lineHeight: lineHeight)
    }

    private static func textBlock(_ c: SongCredits, heavy: CTFont, medium: CTFont, x: CGFloat, maxWidth: CGFloat, originalString original: String,
        metrics m: (fontSize: CGFloat, lineHeight: CGFloat, gap: CGFloat, capHeight: CGFloat, inset: CGFloat)) -> TextBlock {
        let citationLines = wrap(c.citationRuns, heavy: heavy, medium: medium, maxWidth: maxWidth, maxLines: 3)
        let originalLine: CTLine? = original.isEmpty ? nil : fit(attributed(original, font: medium), maxWidth: maxWidth, medium: medium)
        // Build upward from the bottom: the original artist sits on the inset, a rule with equal spacing above it, then the citation.
        let originalBaseline = m.inset
        let ruleY: CGFloat? = originalLine == nil ? nil : originalBaseline + m.capHeight + m.gap
        let citationBottom = ruleY.map { $0 + m.gap } ?? m.inset
        var result = TextBlock()
        let count = citationLines.count
        for (index, line) in citationLines.enumerated() {
            result.lines.append(Line(line: line, origin: CGPoint(x: x, y: citationBottom + CGFloat(count - 1 - index) * m.lineHeight)))
        }
        if let originalLine { result.lines.append(Line(line: originalLine, origin: CGPoint(x: x, y: originalBaseline))) }
        result.citationLineCount = count
        result.ruleY = ruleY
        result.top = originalLine == nil ? 0 : originalBaseline + m.capHeight
        if count > 0 { result.top = max(result.top, citationBottom + CGFloat(count - 1) * m.lineHeight + m.capHeight) }
        result.width = result.lines.map { min(maxWidth, CGFloat(CTLineGetTypographicBounds($0.line, nil, nil, nil))) }.max() ?? 0
        for line in result.lines {
            let lineWidth = min(maxWidth, CGFloat(CTLineGetTypographicBounds(line.line, nil, nil, nil)))
            result.bounds = result.bounds.union(CGRect(x: line.origin.x, y: line.origin.y, width: lineWidth, height: m.capHeight))
        }
        return result
    }

    static func attributed(_ text: String, font: CTFont) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)])
    }

    /// Word wraps the citation; the last permitted line ends with an ellipsis when text remains.
    static func wrap(_ runs: [(text: String, isTitle: Bool)], heavy: CTFont, medium: CTFont, maxWidth: CGFloat, maxLines: Int) -> [CTLine] {
        let text = NSMutableAttributedString()
        for run in runs {
            text.append(attributed(run.text, font: run.isTitle ? heavy : medium))
        }
        let length = text.length
        guard length > 0 else { return [] }
        let typesetter = CTTypesetterCreateWithAttributedString(text)
        var lines: [CTLine] = []
        var start = 0
        while start < length {
            if lines.count == maxLines - 1 {
                let rest = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: length - start))
                lines.append(fit(rest, maxWidth: maxWidth, medium: medium))
                break
            }
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(maxWidth)))
            lines.append(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count)))
            start += count
        }
        return lines
    }

    static func fit(_ line: CTLine, maxWidth: CGFloat, medium: CTFont) -> CTLine {
        guard CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) > maxWidth else { return line }
        // Ostrich Sans has no U+2026 glyph, so the ellipsis is three periods set in the same face.
        let token = CTLineCreateWithAttributedString(attributed("...", font: medium))
        return CTLineCreateTruncatedLine(line, Double(maxWidth), .end, token) ?? line
    }

    static func fit(_ text: NSAttributedString, maxWidth: CGFloat, medium: CTFont) -> CTLine {
        fit(CTLineCreateWithAttributedString(text), maxWidth: maxWidth, medium: medium)
    }
}
