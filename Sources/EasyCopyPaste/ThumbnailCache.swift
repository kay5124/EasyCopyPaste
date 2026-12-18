import AppKit
import ImageIO

final class ThumbnailCache: @unchecked Sendable {
    private let cache = NSCache<NSString, NSImage>()
    static let maxPixelSize = 480

    init() {
        cache.countLimit = 300
    }

    func cached(for key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    func thumbnail(for url: URL, key: String) -> NSImage? {
        if let hit = cached(for: key) { return hit }
        guard let image = Self.makeThumbnail(url: url) else { return nil }
        cache.setObject(image, forKey: key as NSString)
        return image
    }

    func load(url: URL, key: String) async -> NSImage? {
        if let hit = cached(for: key) { return hit }
        return await Task.detached(priority: .userInitiated) { [self] in
            self.thumbnail(for: url, key: key)
        }.value
    }

    func evict(keys: [String]) {
        keys.forEach { cache.removeObject(forKey: $0 as NSString) }
    }

    private static func makeThumbnail(url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}
