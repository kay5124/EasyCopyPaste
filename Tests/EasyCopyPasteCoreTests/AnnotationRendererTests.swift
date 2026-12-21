import CoreGraphics
import ImageIO
import XCTest
@testable import EasyCopyPasteCore

/// 以真實 CGImage 渲染再逐像素讀回驗證。
private struct RGBA: Equatable {
    let r: UInt8, g: UInt8, b: UInt8, a: UInt8

    var isWhite: Bool { r > 245 && g > 245 && b > 245 }
    var isRedDominant: Bool { r > 200 && g < 110 && b < 110 }
}

private final class PixelReader {
    let width: Int
    let height: Int
    private var bytes: [UInt8]

    init(_ image: CGImage) {
        width = image.width
        height = image.height
        bytes = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// 左上原點（與標註座標一致）。
    subscript(x: Int, y: Int) -> RGBA {
        let offset = (y * width + x) * 4
        return RGBA(r: bytes[offset], g: bytes[offset + 1], b: bytes[offset + 2], a: bytes[offset + 3])
    }
}

private enum TestImages {
    /// 左半白、右半黑，方便看出裁切位置。
    static func split(width: Int = 200, height: Int = 100) -> CGImage {
        draw(width: width, height: height) { context in
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        }
    }

    static func white(width: Int = 200, height: Int = 100) -> CGImage {
        draw(width: width, height: height) { context in
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// 每像素顏色都不同的漸層，馬賽克後同一方塊內必須完全相同。
    static func gradient(width: Int = 64, height: Int = 64) -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                bytes[offset] = UInt8(x * 255 / (width - 1))
                bytes[offset + 1] = UInt8(y * 255 / (height - 1))
                bytes[offset + 2] = UInt8((x + y) % 256)
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    private static func draw(width: Int, height: Int, _ body: (CGContext) -> Void) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        body(context)
        return context.makeImage()!
    }
}

final class AnnotationRendererTests: XCTestCase {
    private let red = AnnotationStyle(color: .red, size: .medium)

    func testRendersAtOriginalPixelSizeWithoutAnnotations() throws {
        let image = TestImages.split()
        let document = AnnotationDocument(imageSize: CGSize(width: 200, height: 100))
        let output = try XCTUnwrap(AnnotationRenderer.render(document, on: image))
        XCTAssertEqual(output.width, 200)
        XCTAssertEqual(output.height, 100)
        let pixels = PixelReader(output)
        XCTAssertTrue(pixels[10, 10].isWhite)
        XCTAssertEqual(pixels[190, 90].r, 0, "右半維持黑色，沒有上下或左右顛倒")
    }

    func testVectorAnnotationsAreDrawnIntoPixels() throws {
        let image = TestImages.white(width: 300, height: 200)
        var document = AnnotationDocument(imageSize: CGSize(width: 300, height: 200))
        document.add(.rectangle(CGRect(x: 20, y: 20, width: 100, height: 60)), style: red)
        document.add(.line(start: CGPoint(x: 150, y: 10), end: CGPoint(x: 290, y: 10)), style: red)
        document.add(.arrow(start: CGPoint(x: 150, y: 150), end: CGPoint(x: 280, y: 150)), style: red)
        document.add(.ellipse(CGRect(x: 150, y: 40, width: 100, height: 60)), style: red)
        document.add(.pen([CGPoint(x: 20, y: 120), CGPoint(x: 60, y: 125), CGPoint(x: 100, y: 120)]), style: red)
        let output = try XCTUnwrap(AnnotationRenderer.render(document, on: image))
        let pixels = PixelReader(output)

        XCTAssertTrue(pixels[20, 50].isRedDominant, "矩形左邊框")
        XCTAssertTrue(pixels[70, 50].isWhite, "矩形是空心的")
        XCTAssertTrue(pixels[200, 10].isRedDominant, "直線")
        XCTAssertTrue(pixels[275, 150].isRedDominant, "箭頭尖端附近是實心")
        XCTAssertTrue(pixels[265, 156].isRedDominant, "箭頭頭部比線身寬")
        XCTAssertTrue(pixels[200, 140].isWhite, "箭身旁邊不受影響")
        XCTAssertTrue(pixels[150, 70].isRedDominant, "橢圓最左點")
        XCTAssertTrue(pixels[200, 70].isWhite, "橢圓是空心的")
        XCTAssertTrue(pixels[60, 123].isRedDominant, "手繪筆跡")
    }

    func testHighlighterIsTranslucent() throws {
        let image = TestImages.split()
        var document = AnnotationDocument(imageSize: CGSize(width: 200, height: 100))
        document.add(.highlighter([CGPoint(x: 10, y: 50), CGPoint(x: 190, y: 50)]), style: AnnotationStyle(color: .yellow, size: .thick))
        let pixels = PixelReader(try XCTUnwrap(AnnotationRenderer.render(document, on: image)))
        let onWhite = pixels[50, 50]
        let onBlack = pixels[150, 50]
        XCTAssertGreaterThan(onWhite.r, 240)
        XCTAssertLessThan(onWhite.b, 200, "白底上變黃")
        XCTAssertGreaterThan(onBlack.r, 60)
        XCTAssertLessThan(onBlack.r, 160, "黑底仍透出底色，不是不透明的黃")
    }

    func testTextAndStepBadgeAreDrawnWithReadableBackdrop() throws {
        let image = TestImages.split(width: 400, height: 200)
        var document = AnnotationDocument(imageSize: CGSize(width: 400, height: 200))
        let textID = try XCTUnwrap(document.add(.text(origin: CGPoint(x: 210, y: 20), string: "重點"), style: red))
        document.add(.step(center: CGPoint(x: 100, y: 150), number: 7), style: AnnotationStyle(color: .blue, size: .thick))
        let pixels = PixelReader(try XCTUnwrap(AnnotationRenderer.render(document, on: image)))

        let box = try XCTUnwrap(document.annotation(withID: textID)?.bounds(scale: 1))
        let pad = AnnotationTextLayout.padding(fontSize: AnnotationStrokeSize.medium.fontSize)
        XCTAssertGreaterThan(pixels[Int(box.minX) + 2, Int(box.midY)].r, 200, "黑底截圖上的文字有淺色底框")
        var redTextPixels = 0
        for y in Int(box.minY + pad.height)..<Int(box.maxY - pad.height) {
            for x in Int(box.minX + pad.width)..<Int(box.maxX - pad.width) where pixels[x, y].isRedDominant {
                redTextPixels += 1
            }
        }
        XCTAssertGreaterThan(redTextPixels, 20, "文字筆畫確實畫進像素")

        let badgeEdge = pixels[100 - 16, 150]
        XCTAssertTrue(badgeEdge.b > 200 && badgeEdge.r < 80, "步驟序號是實心藍色圓")
        var whiteDigitPixels = 0
        for y in 140..<160 {
            for x in 92..<108 where pixels[x, y].isWhite { whiteDigitPixels += 1 }
        }
        XCTAssertGreaterThan(whiteDigitPixels, 10, "圓心有白色數字")
    }

    func testMosaicPixelatesBlocksAndHidesOriginalDetail() throws {
        let image = TestImages.gradient()
        var document = AnnotationDocument(imageSize: CGSize(width: 64, height: 64))
        document.add(.mosaic(CGRect(x: 8, y: 8, width: 32, height: 32)), style: AnnotationStyle(color: .red, size: .thin))
        let block = AnnotationRenderer.blockSize(for: AnnotationStyle(size: .thin), scale: 1)
        XCTAssertEqual(block, 8)

        let original = PixelReader(image)
        let pixels = PixelReader(try XCTUnwrap(AnnotationRenderer.render(document, on: image)))
        for blockY in stride(from: 8, to: 40, by: block) {
            for blockX in stride(from: 8, to: 40, by: block) {
                let reference = pixels[blockX, blockY]
                for y in blockY..<(blockY + block) {
                    for x in blockX..<(blockX + block) {
                        XCTAssertEqual(pixels[x, y], reference, "方塊 (\(blockX),\(blockY)) 內每個像素都要同色")
                    }
                }
            }
        }
        XCTAssertNotEqual(pixels[8, 8], original[8, 8], "方塊顏色是平均值，不是原像素")
        XCTAssertNotEqual(pixels[8, 8], pixels[16, 8], "相鄰方塊不同色，仍看得出大略色塊")
        XCTAssertEqual(pixels[50, 50], original[50, 50], "馬賽克範圍外不受影響")
        XCTAssertEqual(pixels[7, 20], original[7, 20])
    }

    func testMosaicIsAppliedBeforeOtherAnnotations() throws {
        let image = TestImages.gradient()
        var document = AnnotationDocument(imageSize: CGSize(width: 64, height: 64))
        document.add(.line(start: CGPoint(x: 0, y: 20), end: CGPoint(x: 63, y: 20)), style: red)
        document.add(.mosaic(CGRect(x: 0, y: 0, width: 64, height: 64)), style: AnnotationStyle(size: .thick))
        let pixels = PixelReader(try XCTUnwrap(AnnotationRenderer.render(document, on: image)))
        XCTAssertTrue(pixels[30, 20].isRedDominant, "向量標註畫在馬賽克之上，不會被糊掉")
    }

    func testCropOutputsExactPixelSizeAndKeepsAnnotationsAligned() throws {
        let image = TestImages.split()
        var document = AnnotationDocument(imageSize: CGSize(width: 200, height: 100))
        document.add(.rectangle(CGRect(x: 120, y: 30, width: 40, height: 30)), style: red)
        document.applyCrop(CGRect(x: 90, y: 20, width: 73, height: 51))
        let output = try XCTUnwrap(AnnotationRenderer.render(document, on: image))
        XCTAssertEqual(output.width, 73)
        XCTAssertEqual(output.height, 51)

        let pixels = PixelReader(output)
        XCTAssertTrue(pixels[5, 25].isWhite, "原圖 x=95 是白色")
        XCTAssertEqual(pixels[20, 5].r, 0, "原圖 x=110 是黑色")
        XCTAssertTrue(pixels[30, 25].isRedDominant, "矩形左邊框在原圖 x=120 → 輸出 x=30")
        XCTAssertTrue(pixels[50, 10].isRedDominant, "矩形上邊框在原圖 y=30 → 輸出 y=10")
    }

    func testRetinaScalePreservesPixelsWidensStrokesAndWritesDPI() throws {
        let image = TestImages.white(width: 400, height: 200)
        var document = AnnotationDocument(imageSize: CGSize(width: 400, height: 200), scale: 2)
        document.add(.line(start: CGPoint(x: 0, y: 100), end: CGPoint(x: 400, y: 100)), style: red)
        let data = try XCTUnwrap(AnnotationRenderer.pngData(document, on: image))
        let loaded = try XCTUnwrap(AnnotationRenderer.loadImage(data: data))
        XCTAssertEqual(loaded.pixelSize, CGSize(width: 400, height: 200), "Retina 原圖不降解析度")
        XCTAssertEqual(loaded.scale, 2, "PNG 帶回 144 DPI")

        let pixels = PixelReader(loaded.image)
        XCTAssertTrue(pixels[200, 103].isRedDominant, "中等 4pt × 2 = 8px 線寬，偏離 3px 仍在線上")
        XCTAssertTrue(pixels[200, 106].isWhite)
    }

    func testLoadImageReadsScaleFromDPIAndDefaultsToOne() throws {
        let image = TestImages.white(width: 10, height: 10)
        let plain = try XCTUnwrap(AnnotationRenderer.pngData(from: image, scale: 1))
        XCTAssertEqual(AnnotationRenderer.loadImage(data: plain)?.scale, 1)
        let retina = try XCTUnwrap(AnnotationRenderer.pngData(from: image, scale: 2))
        XCTAssertEqual(AnnotationRenderer.loadImage(data: retina)?.scale, 2)
        XCTAssertNil(AnnotationRenderer.loadImage(data: Data([1, 2, 3])))
    }

    func testTextBoxGrowsWithLinesAndFontSize() {
        let one = AnnotationTextLayout.boxSize(for: "一行", fontSize: 22)
        let two = AnnotationTextLayout.boxSize(for: "一行\n第二行比較長", fontSize: 22)
        let big = AnnotationTextLayout.boxSize(for: "一行", fontSize: 44)
        XCTAssertGreaterThan(two.height, one.height * 1.5)
        XCTAssertGreaterThan(two.width, one.width)
        XCTAssertGreaterThan(big.width, one.width * 1.6)
    }
}
