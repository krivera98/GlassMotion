import AVFoundation
import Foundation
import ImageIO

struct ExtractedMedia {
    var frames: [CGImage]
    /// Seconds for one loop.
    var duration: TimeInterval
}

enum ExtractError: LocalizedError {
    case unreadable

    var errorDescription: String? { "This file couldn't be read as an image, GIF or video." }
}

/// Turns GIFs, animated PNG/WebP, photos and video clips into a small set of frames
/// the widget can afford to hold in memory.
enum FrameExtractor {
    /// Widgets have a memory limit of roughly 30 MB, and every frame is drawn at once.
    static let maxFrames = 30
    /// Only the start of a video is used.
    static let maxVideoSeconds: Double = 4
    static let videoFramesPerSecond: Double = 10
    /// Total decoded pixels for one item (~18 MB at 4 bytes a pixel).
    static let pixelBudget: Double = 4_500_000

    /// Fewer frames get more resolution; a still photo gets up to 1000 px.
    static func maxPixelSide(forFrameCount count: Int) -> Int {
        Int(min(1000, (pixelBudget / Double(max(count, 1))).squareRoot()))
    }

    // MARK: GIF, APNG, WebP, photos

    static func extract(fromImageData data: Data) throws -> ExtractedMedia {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw ExtractError.unreadable
        }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { throw ExtractError.unreadable }

        let delays = (0..<count).map { frameDelay(source, index: $0) }
        let total = delays.reduce(0, +)
        let frameCount = min(maxFrames, count)

        // The widget shows every frame for the same time, so pick frames evenly in time.
        var indices: [Int] = []
        var elapsed = 0.0
        var current = 0
        for step in 0..<frameCount {
            let time = total * Double(step) / Double(frameCount)
            while current < count - 1 && elapsed + delays[current] <= time {
                elapsed += delays[current]
                current += 1
            }
            indices.append(current)
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSide(forFrameCount: frameCount),
        ]
        let frames = indices.compactMap {
            CGImageSourceCreateThumbnailAtIndex(source, $0, options as CFDictionary)
        }
        guard !frames.isEmpty else { throw ExtractError.unreadable }
        return ExtractedMedia(frames: frames, duration: frames.count > 1 ? max(total, 0.1) : 0)
    }

    private static func frameDelay(_ source: CGImageSource, index: Int) -> Double {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil)
            as? [CFString: Any] else { return 0.1 }
        let formats: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
        ]
        for (dictionaryKey, unclampedKey, clampedKey) in formats {
            guard let dictionary = properties[dictionaryKey] as? [CFString: Any] else { continue }
            let delay = (dictionary[unclampedKey] as? Double) ?? (dictionary[clampedKey] as? Double) ?? 0
            // Browsers treat tiny delays as 0.1 s; do the same.
            return delay < 0.02 ? 0.1 : delay
        }
        return 0.1
    }

    // MARK: Video

    static func extract(fromVideoAt url: URL) async throws -> ExtractedMedia {
        let asset = AVURLAsset(url: url)
        let seconds = try await asset.load(.duration).seconds
        guard seconds.isFinite, seconds > 0 else { throw ExtractError.unreadable }

        let clipLength = min(seconds, maxVideoSeconds)
        let frameCount = max(2, min(maxFrames, Int((clipLength * videoFramesPerSecond).rounded())))
        let side = maxPixelSide(forFrameCount: frameCount)

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: side, height: side)
        let tolerance = CMTime(seconds: 0.5 / videoFramesPerSecond, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        var frames: [CGImage] = []
        for step in 0..<frameCount {
            let time = CMTime(seconds: clipLength * Double(step) / Double(frameCount), preferredTimescale: 600)
            let (image, _) = try await generator.image(at: time)
            frames.append(image)
        }
        return ExtractedMedia(frames: frames, duration: clipLength)
    }
}

/// Runs off the main thread: these functions are not tied to the main actor.
enum Importer {
    @discardableResult
    static func importImage(data: Data, name: String) async throws -> MediaItem {
        let media = try FrameExtractor.extract(fromImageData: data)
        return try MediaStore.save(frames: media.frames, duration: media.duration, name: name)
    }

    @discardableResult
    static func importVideo(at url: URL, name: String) async throws -> MediaItem {
        let media = try await FrameExtractor.extract(fromVideoAt: url)
        return try MediaStore.save(frames: media.frames, duration: media.duration, name: name)
    }
}
