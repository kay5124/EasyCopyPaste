import AppKit

// 用法：render-icon <icon.svg> <輸出 .iconset 目錄>
// NSImage 從 macOS 14 起可直接讀 SVG；依 iconutil 要求的檔名輸出各尺寸 PNG。

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("用法：render-icon <icon.svg> <AppIcon.iconset>\n".utf8))
    exit(64)
}

let svgURL = URL(fileURLWithPath: arguments[1])
let outputURL = URL(fileURLWithPath: arguments[2], isDirectory: true)

guard let source = NSImage(contentsOf: svgURL), source.isValid else {
    FileHandle.standardError.write(Data("無法讀取 SVG：\(svgURL.path)\n".utf8))
    exit(1)
}

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

do {
    try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
    for variant in variants {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: variant.pixels, pixelsHigh: variant.pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { throw NSError(domain: "render-icon", code: 2) }
        rep.size = NSSize(width: variant.pixels, height: variant.pixels)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(in: NSRect(x: 0, y: 0, width: variant.pixels, height: variant.pixels))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "render-icon", code: 3)
        }
        try png.write(to: outputURL.appendingPathComponent("\(variant.name).png"))
    }
} catch {
    FileHandle.standardError.write(Data("輸出圖示失敗：\(error)\n".utf8))
    exit(1)
}
