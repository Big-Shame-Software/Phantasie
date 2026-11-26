import Foundation
import CoreGraphics
import ImageIO

/// Album art for the label. Decoded once and downscaled on load, so a large image is never held at full size.
public struct CoverArt: Hashable, @unchecked Sendable {
    public static let maxPixelSize = 1024
    public let image: CGImage
    private let id = UUID()

    public static func == (lhs: CoverArt, rhs: CoverArt) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// Throws a plain message when the data is not a readable image.
    public init(data: Data) throws {
        try self.init(source: CGImageSourceCreateWithData(data as CFData, nil))
    }
    public init(url: URL) throws {
        try self.init(source: CGImageSourceCreateWithURL(url as CFURL, nil))
    }
    private init(source: CGImageSource?) throws {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: CoverArt.maxPixelSize]
        guard let source, CGImageSourceGetCount(source) > 0,
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw PhantasieError.message("This file is not a readable image. Choose a JPEG or PNG.")
        }
        image = thumbnail
    }
}
