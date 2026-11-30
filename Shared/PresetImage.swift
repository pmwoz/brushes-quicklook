import CoreGraphics
import Foundation
import ImageIO

/// A Krita preset's own picture: a stroke, never the tip. brushkit hands it over as PNG bytes.
enum PresetImage {
    /// A PNG declared larger than this on either side is refused before it is decoded. Krita draws a
    /// preset's picture at 200 px and a bundle's MyPaint `_prev.png` at up to 512 px.
    static let maxSourceSide = 2048
    /// The most bytes the decoded pictures of one load take together. Later pictures are not decoded.
    static let maxBytesPerLoad = 64 << 20

    /// Decodes `png` at most `maxPixelSize` pixels on its longer side. Returns nil for anything but a PNG
    /// within `maxSourceSide`.
    static func make(png: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.png",
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...maxSourceSide).contains(width), (1...maxSourceSide).contains(height)
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize),
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }
}
