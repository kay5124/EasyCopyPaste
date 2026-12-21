import AppKit
import EasyCopyPasteCore

/// `--sample-data`／`--render-readme-images` 用的中性假截圖：只有色塊與線條、沒有任何文字或個人資料，時間固定，產出的圖可重現。
/// 建在暫存目錄：2 張已歸檔（圖表、色票）＋2 張本次批次（程式碼、聊天）。
@MainActor
enum PreviewSampleCaptures {
    private enum Style { case dashboard, swatches, code, chat }

    private static let captures: [(style: Style, source: CaptureSource, minutesAfterStart: TimeInterval)] = [
        (.dashboard, .window, 0),
        (.swatches, .region, 3.5),
        (.code, .window, 19.2),
        (.chat, .fullScreen, 20.4),
    ]
    private static let archivedCount = 2
    private static let start = Date(timeIntervalSince1970: 1_797_820_328)
    private static let pixelSize = (width: 1200, height: 760)

    static func makeStore() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("EasyCopyPastePreview-\(UUID().uuidString)", isDirectory: true)
        var nextIndex = 0
        let store = CaptureStore(rootDirectory: root, retentionLimit: RetentionPolicy.defaultLimit, now: {
            defer { nextIndex += 1 }
            let index = min(nextIndex, captures.count - 1)
            return start.addingTimeInterval(captures[index].minutesAfterStart * 60)
        })
        do {
            try store.load()
            for (index, capture) in captures.enumerated() {
                guard let png = render(capture.style) else { throw CocoaError(.fileWriteUnknown) }
                _ = try store.add(imageData: png, source: capture.source)
                if index == archivedCount - 1 {
                    _ = try store.archivePendingBatch()
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
        return root
    }

    private static func render(_ style: Style) -> Data? {
        let (width, height) = pixelSize
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        let canvas = NSRect(x: 0, y: 0, width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        switch style {
        case .dashboard: drawDashboard(in: canvas)
        case .swatches: drawSwatches(in: canvas)
        case .code: drawCode(in: canvas)
        case .chat: drawChat(in: canvas)
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    private static func fillRounded(_ rect: NSRect, radius: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }

    private static func drawWindowChrome(in canvas: NSRect, background: NSColor, titleBar: NSColor) -> NSRect {
        background.setFill()
        canvas.fill()
        let titleBarHeight: CGFloat = 44
        titleBar.setFill()
        NSRect(x: 0, y: canvas.maxY - titleBarHeight, width: canvas.width, height: titleBarHeight).fill()
        for (index, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 20 + CGFloat(index) * 26, y: canvas.maxY - 30, width: 16, height: 16)).fill()
        }
        return NSRect(x: 0, y: 0, width: canvas.width, height: canvas.height - titleBarHeight)
    }

    private static func drawDashboard(in canvas: NSRect) {
        let content = drawWindowChrome(in: canvas, background: NSColor(white: 0.96, alpha: 1), titleBar: NSColor(white: 0.9, alpha: 1))
        let tileColors: [NSColor] = [.systemBlue, .systemGreen, .systemOrange, .systemPurple]
        let tileWidth = (content.width - 60 - 3 * 24) / 4
        for (index, color) in tileColors.enumerated() {
            let tile = NSRect(x: 30 + CGFloat(index) * (tileWidth + 24), y: content.maxY - 150, width: tileWidth, height: 110)
            fillRounded(tile, radius: 14, .white)
            fillRounded(NSRect(x: tile.minX + 22, y: tile.maxY - 40, width: tileWidth * 0.45, height: 12), radius: 6, NSColor(white: 0.82, alpha: 1))
            fillRounded(NSRect(x: tile.minX + 22, y: tile.minY + 24, width: tileWidth * 0.55, height: 26), radius: 8, color)
        }
        let chart = NSRect(x: 30, y: 30, width: content.width - 60, height: content.maxY - 210)
        fillRounded(chart, radius: 16, .white)
        let values: [CGFloat] = [0.18, 0.34, 0.3, 0.52, 0.46, 0.64, 0.6, 0.78, 0.72, 0.9]
        let line = NSBezierPath()
        for (index, value) in values.enumerated() {
            let point = NSPoint(x: chart.minX + 50 + CGFloat(index) * (chart.width - 100) / CGFloat(values.count - 1),
                                y: chart.minY + 40 + value * (chart.height - 80))
            index == 0 ? line.move(to: point) : line.line(to: point)
        }
        NSColor.systemOrange.setStroke()
        line.lineWidth = 6
        line.lineJoinStyle = .round
        line.stroke()
    }

    private static func drawSwatches(in canvas: NSRect) {
        NSColor(calibratedRed: 1, green: 0.96, blue: 0.92, alpha: 1).setFill()
        canvas.fill()
        let colors: [NSColor] = [.systemRed, .systemOrange, .systemGreen, .systemBlue, .systemIndigo, .systemPink]
        let columns = 3
        let gap: CGFloat = 40
        let tileWidth = (canvas.width - CGFloat(columns + 1) * gap) / CGFloat(columns)
        let tileHeight = (canvas.height - 3 * gap) / 2
        for (index, color) in colors.enumerated() {
            let column = CGFloat(index % columns)
            let row = CGFloat(index / columns)
            let tile = NSRect(x: gap + column * (tileWidth + gap), y: canvas.maxY - gap - tileHeight - row * (tileHeight + gap),
                              width: tileWidth, height: tileHeight)
            fillRounded(tile, radius: 26, color.withAlphaComponent(0.88))
        }
    }

    private static func drawCode(in canvas: NSRect) {
        let content = drawWindowChrome(in: canvas, background: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.13, alpha: 1),
                                       titleBar: NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.19, alpha: 1))
        let palette: [NSColor] = [.systemPurple, .systemBlue, .systemGreen, .systemPink, .systemYellow, .systemTeal]
        let lineHeight: CGFloat = 34
        let lineCount = Int((content.height - 40) / lineHeight)
        for row in 0..<lineCount {
            let y = content.maxY - 40 - CGFloat(row) * lineHeight
            fillRounded(NSRect(x: 24, y: y, width: 26, height: 12), radius: 4, NSColor(white: 0.35, alpha: 1))
            var x: CGFloat = 80 + CGFloat((row * 7) % 4) * 36
            for token in 0..<(2 + (row * 5) % 4) {
                let width = CGFloat(50 + ((row * 31 + token * 17) % 110))
                fillRounded(NSRect(x: x, y: y, width: width, height: 14), radius: 5, palette[(row + token * 2) % palette.count].withAlphaComponent(0.85))
                x += width + 14
            }
        }
    }

    private static func drawChat(in canvas: NSRect) {
        let content = drawWindowChrome(in: canvas, background: NSColor(white: 0.97, alpha: 1), titleBar: NSColor(white: 0.92, alpha: 1))
        let sidebar = NSRect(x: 0, y: 0, width: 300, height: content.height)
        NSColor(white: 0.93, alpha: 1).setFill()
        sidebar.fill()
        for row in 0..<8 {
            let y = sidebar.maxY - 70 - CGFloat(row) * 76
            NSColor(calibratedRed: 0.8, green: 0.82, blue: 0.97, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 24, y: y, width: 40, height: 40)).fill()
            fillRounded(NSRect(x: 80, y: y + 24, width: 150, height: 12), radius: 6, NSColor(white: 0.6, alpha: 1))
            fillRounded(NSRect(x: 80, y: y + 4, width: 190, height: 10), radius: 5, NSColor(white: 0.8, alpha: 1))
        }
        let bubbles: [(fromMe: Bool, width: CGFloat)] = [(false, 420), (true, 360), (false, 520), (true, 300), (false, 380)]
        for (index, bubble) in bubbles.enumerated() {
            let y = content.maxY - 90 - CGFloat(index) * 100
            let x = bubble.fromMe ? content.maxX - 40 - bubble.width : sidebar.maxX + 40
            fillRounded(NSRect(x: x, y: y, width: bubble.width, height: 52), radius: 18,
                        bubble.fromMe ? NSColor.systemIndigo : NSColor(white: 0.88, alpha: 1))
        }
        fillRounded(NSRect(x: sidebar.maxX + 30, y: 24, width: content.width - sidebar.width - 60, height: 52), radius: 26, NSColor(white: 0.9, alpha: 1))
    }
}
