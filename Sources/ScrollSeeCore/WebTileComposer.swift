import CoreGraphics
import Foundation

/// Compose exact viewport coordinates, without visual overlap matching.
final class WebTileComposer {
    let width: Int
    let height: Int
    private let context: CGContext
    private(set) var written = 0

    init(width: Int, height: Int) throws {
        guard width > 0, height > 0, width <= 16000, height <= 16000,
              width <= 14_000_000 / height else { throw StitchError.limit }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw StitchError.unreadable }
        self.width = width
        self.height = height
        self.context = context
        context.interpolationQuality = .none
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// The last viewport may overlap the preceding viewport because scrolling
    /// clamps at the bottom. Keep only the rows not yet written.
    func append(_ tile: CGImage, at origin: Int) throws {
        guard origin >= 0, origin <= written, tile.width == width else { throw StitchError.size }
        let skip = written - origin
        let count = min(tile.height - skip, height - written)
        guard count > 0,
              let part = tile.cropping(to: CGRect(x: 0, y: skip, width: width, height: count))
        else { throw StitchError.overlap }
        context.draw(part, in: CGRect(x: 0, y: height - written - count, width: width, height: count))
        written += count
    }

    func image() throws -> CGImage {
        guard written == height, let image = context.makeImage() else { throw StitchError.overlap }
        return image
    }
}
