import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct LoadedImage {
    public let image: CGImage
    /// 每點幾像素，取自 PNG 的 DPI（144 DPI = 2）；讀不到時為 1。
    public let scale: CGFloat

    public init(image: CGImage, scale: CGFloat) {
        self.image = image
        self.scale = max(1, scale)
    }

    public var pixelSize: CGSize { CGSize(width: image.width, height: image.height) }
}

/// 文字標註的排版：底框尺寸＝文字尺寸＋內距，畫面與輸出共用同一套計算。
public enum AnnotationTextLayout {
    public static func padding(fontSize: CGFloat) -> CGSize {
        CGSize(width: (fontSize * 0.32).rounded(.up), height: (fontSize * 0.18).rounded(.up))
    }

    public static func font(size: CGFloat) -> CTFont {
        CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
    }

    public static func textSize(for string: String, fontSize: CGFloat) -> CGSize {
        let framesetter = CTFramesetterCreateWithAttributedString(attributed(string, fontSize: fontSize, color: CGColor(gray: 0, alpha: 1)))
        let unlimited = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRange(location: 0, length: 0), nil, unlimited, nil)
        let minimumHeight = CTFontGetAscent(font(size: fontSize)) + CTFontGetDescent(font(size: fontSize))
        return CGSize(width: max(suggested.width.rounded(.up), fontSize * 0.5), height: max(suggested.height, minimumHeight).rounded(.up))
    }

    public static func boxSize(for string: String, fontSize: CGFloat) -> CGSize {
        let text = textSize(for: string, fontSize: fontSize)
        let pad = padding(fontSize: fontSize)
        return CGSize(width: text.width + pad.width * 2, height: text.height + pad.height * 2)
    }

    /// 淺色字（白、黃）配半透明黑底，其餘配半透明白底，淺色或深色截圖上都讀得清楚。
    public static func boxColor(for color: AnnotationColor) -> CGColor {
        color.isLight ? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.66) : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.88)
    }

    static func attributed(_ string: String, fontSize: CGFloat, color: CGColor) -> CFAttributedString {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font(size: fontSize),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        return NSAttributedString(string: string, attributes: attributes) as CFAttributedString
    }
}

public enum AnnotationRenderer {
    // MARK: - 讀檔與輸出

    public static func loadImage(data: Data) -> LoadedImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return loadImage(source: source)
    }

    public static func loadImage(url: URL) -> LoadedImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return loadImage(source: source)
    }

    private static func loadImage(source: CGImageSource) -> LoadedImage? {
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let dpi = (properties?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        return LoadedImage(image: image, scale: min(4, max(1, (dpi / 72).rounded())))
    }

    /// 寫成 PNG 並帶回原本的 DPI，貼到其他 App 時顯示尺寸與原截圖相同。
    public static func pngData(from image: CGImage, scale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        let dpi = 72 * max(1, scale)
        let properties: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    public static func pngData(_ document: AnnotationDocument, on image: CGImage) -> Data? {
        guard let rendered = render(document, on: image) else { return nil }
        return pngData(from: rendered, scale: document.scale)
    }

    // MARK: - 合成

    /// 以原圖真實像素輸出：先馬賽克、再裁切、最後畫上向量與文字標註。
    public static func render(_ document: AnnotationDocument, on image: CGImage) -> CGImage? {
        guard let base = applyingMosaics(of: document, to: image) else { return nil }
        let output = document.outputRect.integral
        guard let context = makeContext(width: Int(output.width), height: Int(output.height), like: image) else { return nil }
        context.interpolationQuality = .none
        context.draw(base, in: CGRect(x: -output.minX, y: output.maxY - CGFloat(image.height),
                                      width: CGFloat(image.width), height: CGFloat(image.height)))
        flipToImageCoordinates(context, height: output.height)
        context.translateBy(x: -output.minX, y: -output.minY)
        for annotation in document.annotations where !annotation.isMosaic {
            draw(annotation, in: context, scale: document.scale)
        }
        return context.makeImage()
    }

    /// 只套用馬賽克的整張底圖（不裁切）；編輯畫面以它當底，再即時疊上其他標註。
    public static func applyingMosaics(of document: AnnotationDocument, to image: CGImage) -> CGImage? {
        let mosaics = document.annotations.filter(\.isMosaic)
        guard !mosaics.isEmpty else { return image }
        guard let context = makeContext(width: image.width, height: image.height, like: image) else { return nil }
        let height = CGFloat(image.height)
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width), height: height))
        for annotation in mosaics {
            guard case .mosaic(let rect) = annotation.kind,
                  let tile = pixelated(image, rect: rect, blockSize: blockSize(for: annotation.style, scale: document.scale)) else { continue }
            let region = rect.integral.intersection(CGRect(x: 0, y: 0, width: CGFloat(image.width), height: height))
            context.draw(tile, in: CGRect(x: region.minX, y: height - region.maxY, width: region.width, height: region.height))
        }
        return context.makeImage()
    }

    public static func blockSize(for style: AnnotationStyle, scale: CGFloat) -> Int {
        max(2, Int((style.size.mosaicBlock * scale).rounded()))
    }

    /// 把 `rect`（原圖像素、左上原點）內每個 `blockSize` 方塊填成該塊平均色，回傳只含該區域的圖。
    public static func pixelated(_ image: CGImage, rect: CGRect, blockSize: Int) -> CGImage? {
        let region = rect.integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !region.isNull, region.width >= 1, region.height >= 1, let cropped = image.cropping(to: region) else { return nil }
        let width = cropped.width, height = cropped.height
        guard let context = makeContext(width: width, height: height, like: image) else { return nil }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let buffer = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let bytesPerRow = context.bytesPerRow
        let block = max(1, blockSize)
        for blockY in stride(from: 0, to: height, by: block) {
            for blockX in stride(from: 0, to: width, by: block) {
                let maxY = min(blockY + block, height), maxX = min(blockX + block, width)
                var sums = [Int](repeating: 0, count: 4)
                for y in blockY..<maxY {
                    for x in blockX..<maxX {
                        let offset = y * bytesPerRow + x * 4
                        for channel in 0..<4 { sums[channel] += Int(buffer[offset + channel]) }
                    }
                }
                let count = (maxY - blockY) * (maxX - blockX)
                let average = sums.map { UInt8(($0 + count / 2) / count) }
                for y in blockY..<maxY {
                    for x in blockX..<maxX {
                        let offset = y * bytesPerRow + x * 4
                        for channel in 0..<4 { buffer[offset + channel] = average[channel] }
                    }
                }
            }
        }
        return context.makeImage()
    }

    // MARK: - 單筆標註

    /// `context` 必須已是原圖像素、左上原點、y 向下的座標系（見 `flipToImageCoordinates`）。馬賽克不在這裡畫。
    public static func draw(_ annotation: Annotation, in context: CGContext, scale: CGFloat) {
        let style = annotation.style
        let width = annotation.strokeWidth(scale: scale)
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch annotation.kind {
        case .pen(let points):
            strokeFreehand(points, color: style.color.cgColor(), width: width, in: context)
        case .highlighter(let points):
            strokeFreehand(points, color: style.color.cgColor(alpha: 0.4), width: width, in: context)
        case .arrow(let start, let end):
            let head = AnnotationGeometry.arrowHead(start: start, end: end, lineWidth: width)
            context.setStrokeColor(style.color.cgColor())
            context.setFillColor(style.color.cgColor())
            context.setLineWidth(width)
            context.setLineCap(.butt)
            context.move(to: start)
            context.addLine(to: head.base)
            context.strokePath()
            context.addLines(between: head.polygon)
            context.closePath()
            context.setLineWidth(max(1, width * 0.35))
            context.drawPath(using: .fillStroke)
        case .line(let start, let end):
            context.setStrokeColor(style.color.cgColor())
            context.setLineWidth(width)
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
        case .rectangle(let rect):
            context.setStrokeColor(style.color.cgColor())
            context.setLineWidth(width)
            context.stroke(rect.standardized)
        case .ellipse(let rect):
            context.setStrokeColor(style.color.cgColor())
            context.setLineWidth(width)
            context.strokeEllipse(in: rect.standardized)
        case .text(let origin, let string):
            drawText(string, origin: origin, style: style, scale: scale, in: context)
        case .step(let center, let number):
            drawStep(number, center: center, style: style, scale: scale, in: context)
        case .mosaic:
            break
        }
    }

    /// 把 bitmap context（左下原點）轉成左上原點、y 向下。
    public static func flipToImageCoordinates(_ context: CGContext, height: CGFloat) {
        context.translateBy(x: 0, y: height)
        context.scaleBy(x: 1, y: -1)
    }

    private static func strokeFreehand(_ points: [CGPoint], color: CGColor, width: CGFloat, in context: CGContext) {
        guard let first = points.first else { return }
        if points.count == 1 {
            context.setFillColor(color)
            context.fillEllipse(in: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width))
            return
        }
        context.move(to: first)
        if points.count == 2 {
            context.addLine(to: points[1])
        } else {
            for index in 1..<(points.count - 1) {
                let control = points[index]
                let next = points[index + 1]
                context.addQuadCurve(to: CGPoint(x: (control.x + next.x) / 2, y: (control.y + next.y) / 2), control: control)
            }
            context.addLine(to: points[points.count - 1])
        }
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.strokePath()
    }

    private static func drawText(_ string: String, origin: CGPoint, style: AnnotationStyle, scale: CGFloat, in context: CGContext) {
        let fontSize = style.size.fontSize * scale
        let box = CGRect(origin: origin, size: AnnotationTextLayout.boxSize(for: string, fontSize: fontSize))
        let pad = AnnotationTextLayout.padding(fontSize: fontSize)
        let radius = min(fontSize * 0.28, box.height / 2)
        context.addPath(CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setFillColor(AnnotationTextLayout.boxColor(for: style.color))
        context.fillPath()

        let textRect = box.insetBy(dx: pad.width, dy: pad.height)
        let framesetter = CTFramesetterCreateWithAttributedString(AnnotationTextLayout.attributed(string, fontSize: fontSize, color: style.color.cgColor()))
        context.saveGState()
        context.translateBy(x: textRect.minX, y: textRect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: textRect.width + 1, height: textRect.height), transform: nil)
        CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil), context)
        context.restoreGState()
    }

    private static func drawStep(_ number: Int, center: CGPoint, style: AnnotationStyle, scale: CGFloat, in context: CGContext) {
        let diameter = style.size.stepDiameter * scale
        let circle = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
        context.setShadow(offset: CGSize(width: 0, height: -scale), blur: 3 * scale, color: CGColor(gray: 0, alpha: 0.35))
        context.setFillColor(style.color.cgColor())
        context.fillEllipse(in: circle)
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.setStrokeColor(style.color.isLight ? CGColor(gray: 0, alpha: 0.55) : CGColor(gray: 1, alpha: 0.95))
        context.setLineWidth(max(1, 2 * scale))
        context.strokeEllipse(in: circle.insetBy(dx: scale, dy: scale))

        let textColor = style.color.isLight ? CGColor(gray: 0, alpha: 1) : CGColor(gray: 1, alpha: 1)
        let fontSize = diameter * (number >= 10 ? 0.46 : 0.56)
        let line = CTLineCreateWithAttributedString(AnnotationTextLayout.attributed("\(number)", fontSize: fontSize, color: textColor))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.saveGState()
        context.translateBy(x: center.x - bounds.midX, y: center.y + bounds.midY)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
    }

    private static func makeContext(width: Int, height: Int, like image: CGImage) -> CGContext? {
        guard width > 0, height > 0 else { return nil }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
}
