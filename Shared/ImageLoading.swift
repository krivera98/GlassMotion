import ImageIO
import UIKit

/// Loading pictures at the size they're drawn, not the size they were saved at.
///
/// Widgets have a hard memory limit (about 30 MB), and a decoded picture costs 4 bytes a
/// pixel whatever its file size: a 1000 x 1000 frame is 4 MB even when it's drawn 170
/// points wide. Decoding straight to the size needed (ImageIO's thumbnail path) keeps both
/// the peak and the steady memory down, and less to decode and draw is less battery.
enum ImageLoading {
    /// Pixels per point on the devices the widget runs on.
    static let screenScale: CGFloat = 3

    static let isExtension = Bundle.main.bundlePath.hasSuffix(".appex")

    /// Decodes the image at `url` with its long side at most `maxPixelSide` (never larger
    /// than it is), decoded now rather than when first drawn.
    static func decode(_ url: URL, maxPixelSide: Int?) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let native = pixelSize(of: source)
        let longest = Int(max(native.width, native.height))
        let side = min(maxPixelSide ?? longest, longest)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(16, side),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    /// The same for image data, such as a photo from the library.
    static func decode(_ data: Data, maxPixelSide: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let native = pixelSize(of: source)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(16, min(maxPixelSide, Int(max(native.width, native.height)))),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }

    static func pixelSize(of source: CGImageSource) -> CGSize {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let width = properties[kCGImagePropertyPixelWidth] as? CGFloat ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? CGFloat ?? 0
        return CGSize(width: width, height: height)
    }
}

/// The images rendered in Blender (Shared/Renders), loaded at the size they're drawn and
/// kept in a small cache that iOS can empty when memory runs low.
enum RenderCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        // The widget shares its 30 MB with everything else it draws.
        cache.totalCostLimit = ImageLoading.isExtension ? 10_000_000 : 60_000_000
        return cache
    }()

    private static let lock = NSLock()
    private static var sizes: [String: CGSize] = [:]

    private static func url(_ name: String) -> URL? {
        if name.contains(".") { return Bundle.main.url(forResource: name, withExtension: nil) }
        return Bundle.main.url(forResource: name, withExtension: "png")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg")
    }

    /// The image, decoded big enough to draw `size` points sharply (full size when nil).
    static func image(_ name: String, fitting size: CGSize? = nil) -> UIImage? {
        guard let url = url(name) else { return UIImage(named: name) }
        var side: Int?
        if let size, size.width > 0, size.height > 0 {
            // Rounded up to a step so nearby sizes share one copy.
            let needed = max(size.width, size.height) * ImageLoading.screenScale
            side = Int((needed / 128).rounded(.up) * 128)
        }
        let key = "\(name)@\(side ?? 0)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = ImageLoading.decode(url, maxPixelSide: side) else { return nil }
        let pixels = image.size.width * image.size.height * image.scale * image.scale
        cache.setObject(image, forKey: key, cost: Int(pixels * 4))
        return image
    }

    /// The picture's size in pixels, read from the file without decoding it.
    static func pixelSize(_ name: String) -> CGSize? {
        lock.lock()
        defer { lock.unlock() }
        if let size = sizes[name] { return size }
        guard let url = url(name), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let size = ImageLoading.pixelSize(of: source)
        sizes[name] = size
        return size
    }
}
