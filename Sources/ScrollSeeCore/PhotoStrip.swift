import Foundation
import ImageIO

enum JoinDirection: Codable, Sendable {
    case vertical, horizontal
}

struct PhotoStrip: Sendable {
    let direction: JoinDirection
    let images: [CGImage]
    let automatic: [Range<Int>]
    let unmatched: Int
    let duplicates: Int
    var vertical: Bool { direction == .vertical }

    func needsReview(at index: Int, cuts: [Range<Int>]) -> Bool {
        vertical && unmatched > 0 && index + 1 < cuts.count &&
            automatic[index].upperBound == images[index].height &&
            cuts[index].upperBound == images[index].height && cuts[index + 1].lowerBound == 0
    }

    @concurrent static func prepare(_ data: [Data], direction: JoinDirection, cleanup: Cleanup, cutCount: Int? = nil)
        async throws -> Self
    {
        let strip = try Self(data, direction: direction, cleanup: cleanup)
        // Projects edited before status-area deduplication retain their original indices.
        if let cutCount, cutCount > strip.images.count {
            return try Self(data, direction: direction, cleanup: cleanup, ignoreClock: false)
        }
        return strip
    }

    init(direction: JoinDirection, images: [CGImage], automatic: [Range<Int>], unmatched: Int, duplicates: Int) {
        self.direction = direction
        self.images = images
        self.automatic = automatic
        self.unmatched = unmatched
        self.duplicates = duplicates
    }

    init(_ data: [Data], direction: JoinDirection, cleanup: Cleanup, ignoreClock: Bool = true) throws {
        self.direction = direction
        let vertical = direction == .vertical
        var seen = Set<Data>()
        let inputs = vertical ? data.filter { seen.insert($0).inserted } : data
        guard !inputs.isEmpty else { throw StitchError.unreadable }

        // Budget for fully reopened seams, even when automatic overlap is large.
        let sources = try inputs.map { bytes -> (CGImageSource, Double, Double) in
            guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                let w = info[kCGImagePropertyPixelWidth] as? Int,
                let h = info[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0
            else { throw StitchError.unreadable }
            let rotated = (5...8).contains(info[kCGImagePropertyOrientation] as? Int ?? 1)
            let cross = Double(vertical != rotated ? w : h)
            let ratio = Double(vertical != rotated ? h : w) / cross
            // Retain original pixels unless the frame/canvas budget requires reduction.
            let frameSide = min(16000 / max(1, ratio), sqrt(11_980_000 / ratio))
            return (source, min(cross, frameSide), ratio)
        }
        let extent = sources.reduce(0.0) { $0 + $1.2 }
        let side = Int(min(sources.map { $0.1 }.min()!, 15980 / extent, sqrt(13_980_000 / extent)))
        guard side >= (vertical ? 64 : 16) else { throw StitchError.size }

        // Only the two frames around the current seam can still be modified.
        // Finalize earlier frames immediately instead of retaining both their
        // decoded pixel arrays and a second full array of CGImages.
        var previous: Frame?
        var completed = [CGImage]()
        var ranges = [Range<Int>]()
        var missing = 0
        var previousPixels = [UInt32]()
        var previousSignature = [Int]()
        var previousMasks = [CGRect]()
        for (source, _, ratio) in sources {
            try Task.checkCancellation()
            let length = Int((Double(side) * ratio).rounded())
            var frame = try autoreleasepool {
                guard
                    let image = CGImageSourceCreateThumbnailAtIndex(
                        source, 0,
                        [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                            kCGImageSourceThumbnailMaxPixelSize: max(side, length),
                        ] as CFDictionary)
                else { throw StitchError.unreadable }
                return try Frame(
                    image, targetWidth: vertical ? side : length, targetHeight: vertical ? length : side)
            }
            // Compare before cleanup so toggling a repair never invalidates manual seam indices.
            if vertical {
                if frame.pixels == previousPixels { continue }
                if ignoreClock, previous?.width == frame.width,
                   frame.onlyClockChanged(from: previousPixels) { continue }
                previousPixels = frame.pixels
            }
            if !vertical || previous == nil { frame.squareTopCorners() }
            if cleanup.homeIndicator { frame.removeHomeIndicator() }
            var start = 0
            if vertical {
                let signature = frame.signature
                let masks = frame.overlays(cleanup)
                if cleanup.bar { frame.cleanScrollTrack() }
                if let old = previous {
                    let i = ranges.count - 1
                    if let match = Stitcher.offset(
                        old, frame, previousSignature, signature, photos: true),
                        match.dy + length > old.height,
                        let seam = match.seam(old, frame, after: ranges[i].lowerBound)
                    {
                        let dy = match.dy
                        ranges[i] = ranges[i].lowerBound..<seam
                        start = seam - dy
                        Stitcher.repair(old, frame, masks: previousMasks, newMasks: masks, dy: dy, seam: seam) {
                            first, index, pixel in
                            if first { previous?.pixels[index] = pixel } else { frame.pixels[index] = pixel }
                        }
                    } else {
                        missing += 1
                    }
                }
                previousSignature = signature
                previousMasks = masks
            }
            if let finished = previous {
                completed.append(try Stitcher.image(finished.pixels, width: finished.width))
            }
            ranges.append(start..<length)
            previous = frame
        }
        if let finished = previous {
            completed.append(try Stitcher.image(finished.pixels, width: finished.width))
        }
        images = completed
        automatic = ranges
        unmatched = missing
        duplicates = data.count - completed.count
    }

    @concurrent func compose(_ cuts: [Range<Int>]) async throws -> CGImage {
        try image(cuts)
    }

    func image(_ cuts: [Range<Int>]? = nil) throws -> CGImage {
        let ranges = cuts ?? automatic
        guard ranges.count == images.count else { throw StitchError.size }
        for (image, range) in zip(images, ranges) {
            guard range.lowerBound >= 0, !range.isEmpty,
                range.upperBound <= (vertical ? image.height : image.width)
            else { throw StitchError.size }
        }
        let length = ranges.reduce(0) { $0 + $1.count }
        let width = vertical ? images[0].width : length
        let height = vertical ? length : images[0].height
        guard max(width, height) <= 16000, width * height <= 14_000_000 else { throw StitchError.limit }
        guard
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw StitchError.unreadable }
        var cursor = 0
        for (image, range) in zip(images, ranges) {
            try Task.checkCancellation()
            let rect =
                vertical
                ? CGRect(x: 0, y: range.lowerBound, width: width, height: range.count)
                : CGRect(x: range.lowerBound, y: 0, width: range.count, height: height)
            guard let part = image.cropping(to: rect) else { throw StitchError.size }
            ctx.draw(
                part,
                in: CGRect(
                    x: vertical ? 0 : cursor, y: vertical ? height - cursor - range.count : 0,
                    width: part.width, height: part.height))
            cursor += range.count
        }
        guard let result = ctx.makeImage() else { throw StitchError.unreadable }
        return result
    }
}

private extension Frame {
    func onlyClockChanged(from previous: [UInt32]) -> Bool {
        guard previous.count == pixels.count, width >= 200, height >= width * 2,
              height <= width * 5 / 2 else { return false }
        // Verify both status bars before ignoring changes in the clock corner.
        let end = width * (width * 54 / 390)
        guard pixels[end...].elementsEqual(previous[end...]) else { return false }
        func status(_ values: [UInt32]) -> Int {
            guard let header = try? Stitcher.image(Array(values[..<end]), width: width) else { return 0 }
            return FrameDecoration.statusHeight(in: header)
        }
        let limit = min(status(pixels), status(previous))
        guard limit > 0 else { return false }
        for i in 0..<end where pixels[i] != previous[i] {
            let x = i % width, y = i / width
            if x < width / 18 || x >= width * 3 / 10 || y < width / 50 || y >= limit { return false }
        }
        return true
    }
}
