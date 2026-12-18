import AppKit

// 用法：check-icon <png>…
// 檢查每張圖的四個角落都是透明的（alpha ≤ 0.01）。角落不透明時 Dock、Finder 會出現方框。

let cornerAlphaLimit: CGFloat = 0.01
var failed = false

for path in CommandLine.arguments.dropFirst() {
    guard let data = FileManager.default.contents(atPath: path), let rep = NSBitmapImageRep(data: data) else {
        FileHandle.standardError.write(Data("無法讀取圖片：\(path)\n".utf8))
        failed = true
        continue
    }
    let maxX = rep.pixelsWide - 1
    let maxY = rep.pixelsHigh - 1
    let corners = [(0, 0), (maxX, 0), (0, maxY), (maxX, maxY)]
    let opaque = corners.compactMap { rep.colorAt(x: $0.0, y: $0.1)?.alphaComponent }.filter { $0 > cornerAlphaLimit }
    if !opaque.isEmpty {
        FileHandle.standardError.write(Data("圖示角落不透明（alpha=\(opaque)）：\(path)\n".utf8))
        failed = true
    }
}

exit(failed ? 1 : 0)
