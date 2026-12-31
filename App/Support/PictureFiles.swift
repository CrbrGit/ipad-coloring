import ColoringCore
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Reads and writes picture files.
nonisolated enum PictureFiles {
    private static let queue = DispatchQueue(label: "pictures", qos: .userInitiated)

    /// Runs `work`, which reads or writes picture files, one after the other on a thread of its own. The system's HEIC decoder may
    /// wait for the few threads that Swift's tasks share, so when tasks decode on all of them, everything stands still for good.
    static func working<Result: Sendable>(_ work: @escaping @Sendable () -> Result) async -> Result {
        await withCheckedContinuation { done in queue.async { done.resume(returning: work()) } }
    }

    /// The picture, at most `maxPixels` on its longest side and turned as the camera was held.
    static func decode(_ data: Data, maxPixels: Int) async -> CGImage? { await working { decodeNow(data, maxPixels: maxPixels) } }

    private static func decodeNow(_ data: Data, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary) else { return nil }
        // As plain pixels. Otherwise it may still be undecoded, and would be decoded by whoever draws it first.
        guard let context = context(width: image.width, height: image.height, .premultipliedFirst) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    static func jpeg(_ image: CGImage, quality: Double) async -> Data? { await working { encode(image, .jpeg, quality: quality) } }

    static func encode(_ image: CGImage, _ type: UTType, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    private static func context(width: Int, height: Int, _ alpha: CGImageAlphaInfo) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: alpha.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    /// The pixels of a decoded picture, `longest` on its longest side, on white where it is transparent.
    static func pixels(_ image: CGImage, longest: Int) -> Pixels? {
        let scale = Double(longest) / Double(max(image.width, image.height))
        let width = Int((Double(image.width) * scale).rounded()), height = Int((Double(image.height) * scale).rounded())
        var data = [UInt8](repeating: 255, count: width * height * 4)
        let isDrawn = data.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.setFillColor(Colour.white.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return isDrawn ? Pixels(data: data, width: width, height: height) : nil
    }

    static func image(_ pixels: Pixels) -> CGImage? {
        CGDataProvider(data: Data(pixels.data) as CFData).flatMap {
            CGImage(width: pixels.width, height: pixels.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pixels.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    /// The drawing of an own picture and a small coloured version of it, or nil when there is nothing to colour in.
    @concurrent static func draw(_ image: CGImage) async -> (drawing: Drawing, thumb: Data)? {
        guard let first = pixels(image, longest: min(Treatment.longest, max(image.width, image.height))) else { return nil }
        let made: (Drawing, Pixels)?
        if Treatment.isLineDrawing(first) {
            made = pixels(image, longest: Treatment.longestLines).flatMap { try? Treatment.lines($0) }
        } else {
            made = (try? Treatment.draw(first)).map { ($0.drawing, Treatment.miniature($0)) }
        }
        guard let (drawing, small) = made, let picture = Self.image(small), let thumb = await jpeg(picture, quality: 0.75) else { return nil }
        return (drawing, thumb)
    }
}

/// Small pictures for lists, decoded off the main thread and kept in memory while there is room.
@MainActor
final class Thumbnails {
    enum Source: Hashable {
        /// Of a picture of the server's library.
        case library(String)
        /// Stored with something the player created. The key changes with the picture.
        case stored(key: String)
    }

    static let shared = Thumbnails()
    private let cache = NSCache<NSString, CGImage>()

    private func key(_ source: Source) -> NSString {
        switch source {
        case .library(let id): "library \(id) \(Catalog.shared.picture(id)?.version ?? "")" as NSString
        case .stored(let key): "stored \(key)" as NSString
        }
    }

    func cached(_ source: Source) -> CGImage? { cache.object(forKey: key(source)) }

    /// One of the library that is missing on this iPad is fetched. `data` gives a stored one.
    func image(_ source: Source, data: () -> Data?) async -> CGImage? {
        if let hit = cached(source) { return hit }
        let key = key(source)
        var file: Data?
        switch source {
        case .library(let id): file = await PictureLibrary.shared.thumb(id)
        case .stored: file = data()
        }
        guard let file, let image = await PictureFiles.decode(file, maxPixels: 700) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}
