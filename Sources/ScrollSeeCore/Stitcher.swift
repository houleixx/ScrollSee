import CoreGraphics
import Foundation

enum StitchError: String, LocalizedError {
    case unreadable = "无法读取画面，请重新选择。"
    case size = "图片过小或录屏中途改变了宽度，请检查素材。"
    case limit = "长图超出处理上限，请分段截取。"
    case overlap = "没有找到可靠的重叠内容，请从上往下慢速滚动，或选择有重叠的截图。"
    var errorDescription: String? { tr(rawValue) }
}

struct Cleanup: Codable, Equatable, Sendable {
    var bar = true
    var dot = true
    var homeIndicator = false
}

struct Stitcher {
    private var previous: Frame?
    private var signature = [Int]()
    private var masks = [CGRect]()
    private var canvas = [UInt32]()
    private(set) var matches = 0
    private(set) var skipped = 0
    private var consecutiveMisses = 0
    private var uncertainSeams = [Int]()
    var reviewRows: [Int] {
        guard consecutiveMisses >= 2, let previous else { return uncertainSeams }
        return uncertainSeams + [canvas.count / previous.width - 1]
    }
    let cleanup: Cleanup

    let fixedDot: CGRect?

    init(_ cleanup: Cleanup = Cleanup(), fixedDot: CGRect? = nil) {
        self.cleanup = cleanup
        self.fixedDot = fixedDot
    }

    // Compare the same number of samples per candidate so short overlaps have no inherent advantage.
    static func offset(_ signature: [Int], _ next: [Int], oldHeight: Int, newHeight: Int) -> Int? {
        let height = min(oldHeight, newHeight)
        let inset = height / 7
        // Anchor the overlap at the bottom of the first image and top of the second.
        let maxShift = oldHeight - (height * 2 + 4) / 5
        func endRow(_ delta: Int) -> Int { min(oldHeight - delta, newHeight) - inset }
        // Contrast depends only on the incoming row, not on the candidate shift.
        // Calculate it once per row instead of once per pixel for every candidate.
        var rowContrast = [Int](repeating: -1, count: newHeight)
        let samplePositions = (0..<64).map { $0 * 16 + ($0 * 7) % 16 }
        var best = Int.max
        var shift = 0
        for delta in 0...maxShift {
            let span = endRow(delta) - inset
            let offset = delta * 16
            var error = 0
            for position in samplePositions {
                let row = (inset + span * position / 1024) * 16
                for x in 0..<16 {
                    error += min(70, abs(next[row + x] - signature[row + offset + x]))
                }
                if error >= best { break }
            }
            guard error < best else { continue }
            var contrast = 0
            for position in samplePositions {
                let y = inset + span * position / 1024
                if rowContrast[y] < 0 {
                    let row = y * 16
                    var value = 0
                    for x in 0..<16 {
                        value += min(70, abs(next[row + x] - next[row + (x + 1) % 16]))
                    }
                    rowContrast[y] = value
                }
                contrast += rowContrast[y]
            }
            if contrast > 1800 && error * 3 < contrast * 2 {
                best = error
                shift = delta
                if best == 0 { break }
            }
        }
        guard best < 1024 * 10 else { return nil }
        // Refine on every scanline. Repeated text baselines can alias the coarse grid.
        var minimum = Double.infinity
        for delta in max(0, shift - 2)...min(maxShift, shift + 2) {
            let end = endRow(delta)
            var error = 0
            for index in (inset * 16)..<(end * 16) {
                error += min(70, abs(next[index] - signature[index + delta * 16]))
            }
            let score = Double(error) / Double(end - inset)
            if score < minimum {
                minimum = score
                shift = delta
            }
        }
        return minimum < 160 ? shift : nil
    }

    mutating func append(_ frame: Frame, minimumShift: Int = 2, flushingPending: Bool = false) throws {
        let w = frame.width
        let h = frame.height
        var frame = frame
        guard let old = previous else {
            signature = frame.signature
            masks = frame.overlays(cleanup, fixedDot: fixedDot)
            if cleanup.bar { frame.cleanScrollTrack() }
            previous = frame
            canvas = frame.pixels
            return
        }
        guard old.width == w else { throw StitchError.size }
        let next = frame.signature
        guard let dy = Self.offset(signature, next, oldHeight: old.height, newHeight: h) else {
            skipped += 1
            consecutiveMisses += 1
            return
        }
        // The final buffered frame precedes any trailing misses.
        let recovered = !flushingPending && consecutiveMisses > 0
        if !flushingPending { consecutiveMisses = 0 }
        let added = dy + h - old.height
        guard added > 0, dy >= minimumShift || h != old.height else { return }
        guard canvas.count + added * w <= min(14_000_000, 16000 * w) else { throw StitchError.limit }
        let newMasks = frame.overlays(cleanup, fixedDot: fixedDot)
        if cleanup.bar { frame.cleanScrollTrack() }
        let base = canvas.count / w - old.height
        var seam = (old.height + dy) / 2
        // A small final drift can put two copies of the button over one
        // another. Keep the already repaired canvas through the second copy.
        if flushingPending, matches > 0, let fixedDot, dy < Int(fixedDot.height),
            Int(fixedDot.maxY) + dy < old.height - h / 7 {
            seam = max(seam, Int(fixedDot.maxY) + dy)
        }
        // Ignore isolated misses bridged by a good overlap. Flag large jumps
        // after a miss, where little shared content remains to verify the join.
        if recovered && dy >= h / 2 { uncertainSeams.append(base + seam) }
        canvas.removeLast((old.height - seam) * w)
        canvas.append(contentsOf: frame.pixels[((seam - dy) * w)...])
        Self.repair(old, frame, masks: masks, newMasks: newMasks, dy: dy) { first, index, pixel in
            canvas[(base + (first ? 0 : dy)) * w + index] = pixel
        }
        previous = frame
        signature = next
        masks = newMasks
        matches += 1
    }

    static func repair(
        _ old: Frame, _ frame: Frame, masks: [CGRect], newMasks: [CGRect], dy: Int,
        write: (Bool, Int, UInt32) -> Void
    ) {
        let w = frame.width, h = frame.height
        let seam = (old.height + dy) / 2
        // Only borrow pixels visible in the other frame, away from fixed headers and footers.
        for (rects, other, source, delta, lower, upper) in [
            (masks, newMasks, frame, -dy, dy + h / 7, seam),
            (newMasks, masks, old, dy, seam - dy, old.height - old.height / 7 - dy),
        ] {
            for rect in rects {
                let lo = max(lower, Int(rect.minY))
                let hi = min(upper, Int(rect.maxY))
                guard lo < hi else { continue }
                for y in lo..<hi {
                    for x in max(0, Int(rect.minX))..<min(w, Int(rect.maxX)) {
                        if other.contains(where: { $0.contains(CGPoint(x: x, y: y + delta)) }) { continue }
                        let index = y * w + x
                        write(delta < 0, index, source.pixels[(y + delta) * w + x])
                    }
                }
            }
        }
    }

    func image() throws -> CGImage {
        guard let w = previous?.width else { throw StitchError.unreadable }
        return try Self.image(canvas, width: w)
    }

    static func image(_ canvas: [UInt32], width w: Int) throws -> CGImage {
        let data = canvas.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: data as CFData),
            let result = CGImage(
                width: w, height: canvas.count / w, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw StitchError.unreadable }
        return result
    }
}
