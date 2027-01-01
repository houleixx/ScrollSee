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
    // Document-coordinate pixels still covered by a confirmed stationary control.
    private var coveredDot = Set<Int>()
    // Matched frames below the splice threshold are still useful for restoring
    // pixels. Retain only their narrow edge bands, not full screen images.
    private var dotSamples = [DotSample]()
    private static let dotSampleBudget = 8 * 1024 * 1024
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


    private struct DotSample {
        let origin: Int
        let x: Int
        let width: Int
        let start: Int
        let end: Int
        let pixels: [UInt32]
        let masks: [CGRect]

        func pixel(x column: Int, documentRow: Int) -> UInt32? {
            let row = documentRow - origin
            guard row >= start, row < end, column >= x, column < x + width,
                  !masks.contains(where: { $0.contains(CGPoint(x: column, y: row)) })
            else { return nil }
            return pixels[(row - start) * width + column - x]
        }
    }

    private mutating func recoverDot(from sample: DotSample, width: Int) {
        // Only overwrite pixels still marked as obscured. Valid original pixels
        // and already restored detail are never replaced by this pass.
        for index in coveredDot {
            guard index >= 0, index < canvas.count,
                  let pixel = sample.pixel(x: index % width, documentRow: index / width)
            else { continue }
            canvas[index] = pixel
            coveredDot.remove(index)
        }
    }

    private mutating func rememberDotSample(_ frame: Frame, origin: Int) {
        guard cleanup.dot, let fixedDot, origin >= 0,
              !dotSamples.contains(where: { $0.origin == origin }) else { return }
        let w = frame.width, h = frame.height
        let x = max(0, Int(fixedDot.minX)), endX = min(w, Int(fixedDot.maxX))
        let start = h / 7, end = h - h / 7
        guard endX > x, end > start else { return }
        let width = endX - x, count = width * (end - start)
        guard count <= Self.dotSampleBudget / MemoryLayout<UInt32>.stride else { return }
        var pixels = [UInt32]()
        pixels.reserveCapacity(count)
        for y in start..<end {
            let first = y * w + x
            pixels.append(contentsOf: frame.pixels[first..<(first + width)])
        }
        let sample = DotSample(origin: origin, x: x, width: width, start: start, end: end,
                               pixels: pixels, masks: frame.overlays(cleanup, fixedDot: fixedDot))
        recoverDot(from: sample, width: w)
        // Bound memory even during long recordings and slow scrolling. Frames at
        // the same document position are redundant and don't displace useful ones.
        while !dotSamples.isEmpty &&
            (dotSamples.count >= 12 ||
             dotSamples.reduce(count, { $0 + $1.pixels.count }) > Self.dotSampleBudget / MemoryLayout<UInt32>.stride) {
            dotSamples.removeFirst()
        }
        dotSamples.append(sample)
    }

    struct Match {
        let dy: Int
        let rows: Range<Int>

        // Stay near the center when the views agree. Move the cut away from
        // changing pixels, while keeping it inside the validated overlap.
        func seam(_ old: Frame, _ frame: Frame, after previousCut: Int = -1) -> Int? {
            let lower = max(rows.lowerBound, previousCut + 1 - dy)
            guard lower < rows.upperBound else { return nil }
            let center = (old.height - dy) / 2
            let middle = max(lower, min(center, rows.upperBound - 1))
            let radius = min(48, rows.count / 4)
            var best = middle, minimum = Int.max
            for y in max(lower, middle - radius)...min(rows.upperBound - 1, middle + radius) {
                var error = abs(y - middle)
                for x in stride(from: 1, to: frame.width - 1, by: max(1, frame.width / 96)) {
                    error += abs(old.gray(x, y + dy) - frame.gray(x, y))
                    error += abs(old.gray(x, y + dy - 1) - frame.gray(x, y - 1))
                }
                if error < minimum { best = y; minimum = error }
            }
            return best + dy
        }
    }

    // Keep separate peaks. An exact match may be only the first copy of a repeated row.
    static func offset(_ old: Frame, _ frame: Frame, _ signature: [Int], _ next: [Int],
                       photos: Bool = false) -> Match? {
        let height = min(old.height, frame.height)
        let maxShift = old.height - (photos ? (height + 3) / 4 : (height * 2 + 4) / 5)
        // Estimate stationary bars only on equal-size views. Never let a static page
        // consume the whole search window.
        func fixedRows(bottom: Bool) -> Int {
            guard old.height == frame.height else { return 0 }
            for i in 0..<(height / 4) {
                let row = (bottom ? height - 1 - i : i) * 16
                var differences = 0
                for x in row..<(row + 16) where abs(signature[x] - next[x]) > 6 {
                    differences += 1
                }
                if differences >= 2 { return i }
            }
            return 0
        }
        let top = fixedRows(bottom: false), bottom = fixedRows(bottom: true)
        func window(_ delta: Int) -> Range<Int>? {
            let overlap = min(old.height - delta, frame.height)
            let inset = min(height / 7, overlap / 4)
            let lo = max(inset, top), hi = overlap - max(inset, bottom)
            guard hi - lo >= max(4, height / 14) else { return nil }
            return lo..<hi
        }

        let positions = (0..<64).map { $0 * 16 + ($0 * 7) % 16 }
        func candidates(_ a: [Int], _ b: [Int]) -> [Int] {
            var scores = [(delta: Int, error: Int)]()
            var contrast = [Int](repeating: -1, count: frame.height)
            for delta in 0...maxShift {
                guard let rows = window(delta) else { continue }
                var error = 0, texture = 0
                for position in positions {
                    let y = rows.lowerBound + rows.count * position / 1024
                    let row = y * 16
                    for x in row..<(row + 16) {
                        error += min(70, abs(b[x] - a[x + delta * 16]))
                    }
                    if error >= 10240 { break }
                    if contrast[y] < 0 {
                        var value = 0
                        for x in 0..<16 {
                            value += min(70, abs(b[row + x] - b[row + (x + 1) % 16]))
                        }
                        contrast[y] = value
                    }
                    texture += contrast[y]
                }
                if error < 10240, texture > 1800, error * 3 < texture * 2 {
                    scores.append((delta, error))
                }
            }
            var peaks = [Int]()
            for candidate in scores.sorted(by: { $0.error < $1.error }) {
                if peaks.allSatisfy({ abs($0 - candidate.delta) > 4 }) {
                    peaks.append(candidate.delta)
                    if peaks.count == 4 { break }
                }
            }
            return peaks
        }

        let central = candidates(signature, next)
        // A dense run of aliases can crowd the true offset out of the shortlist.
        var peaks = central
        let wide = central.isEmpty || central.count == 4
        let a = wide ? old.wideSignature : signature
        let b = wide ? frame.wideSignature : next
        if wide { peaks += candidates(a, b) }
        var refined = Set<Int>()
        for peak in peaks {
            var best = Double.infinity, shift = peak
            for delta in max(0, peak - 2)...min(maxShift, peak + 2) {
                guard let rows = window(delta) else { continue }
                var error = 0
                for i in (rows.lowerBound * 16)..<(rows.upperBound * 16) {
                    error += min(70, abs(b[i] - a[i + delta * 16]))
                }
                let score = Double(error) / Double(rows.count)
                if score < best { best = score; shift = delta }
            }
            if best < 160 { refined.insert(shift) }
        }

        // Validate across the width in RGB. Sample different columns on successive
        // rows so thin glyphs between the coarse columns still contribute.
        var ranked = [(delta: Int, score: Double)]()
        for delta in refined {
            guard let rows = window(delta) else { continue }
            var error = 0, count = 0, detail = 0, centerError = 0
            for y in stride(from: rows.lowerBound, to: rows.upperBound, by: max(1, rows.count / 256)) {
                for column in 1..<49 {
                    let x = (column * 5 + y % 5) * frame.width / 250
                    let i = y * frame.width + x
                    let p = frame.pixels[i], q = old.pixels[i + delta * frame.width]
                    let difference = min(70, abs(Int(p & 255) - Int(q & 255)))
                        + min(70, abs(Int((p >> 8) & 255) - Int((q >> 8) & 255)))
                        + min(70, abs(Int((p >> 16) & 255) - Int((q >> 16) & 255)))
                    error += difference
                    if (10...39).contains(column) { centerError += difference }
                    detail += min(70, abs(frame.gray(x, y) - frame.gray(x, y - 1)))
                    count += 1
                }
            }
            let score = Double(error) / Double(count * 3)
            let short = old.height - delta < height * 2 / 5
            if detail > count / 2, score < (short ? 3 : 10) {
                // Fixed controls near either edge can dominate a sparse text page.
                let center = Double(centerError) / Double(count * 3)
                ranked.append((delta, center + score / 16))
            }
        }
        ranked.sort { $0.score < $1.score }
        guard let best = ranked.first else { return nil }
        if let other = ranked.dropFirst().first, other.score <= best.score * 1.15 + 0.005 { return nil }
        guard let rows = window(best.delta) else { return nil }
        return Match(dy: best.delta, rows: rows)
    }

    mutating func append(_ frame: Frame, minimumShift: Int = 2, flushingPending: Bool = false, bridge: Frame? = nil) throws {
        let w = frame.width
        let h = frame.height
        var frame = frame
        guard let old = previous else {
            signature = frame.signature
            masks = frame.overlays(cleanup, fixedDot: fixedDot)
            if cleanup.bar { frame.cleanScrollTrack() }
            previous = frame
            canvas = frame.pixels
            if cleanup.dot, let fixedDot {
                for y in max(0, min(h, Int(fixedDot.minY)))..<max(0, min(h, Int(fixedDot.maxY))) {
                    for x in max(0, Int(fixedDot.minX))..<min(w, Int(fixedDot.maxX)) {
                        coveredDot.insert(y * w + x)
                    }
                }
            }
            return
        }
        guard old.width == w else { throw StitchError.size }
        let next = frame.signature
        guard let match = Self.offset(old, frame, signature, next) else {
            // Only commit the small buffered step if it connects both sides.
            if let bridge, bridge.height == old.height, bridge.width == w {
                let middle = bridge.signature
                if let first = Self.offset(old, bridge, signature, middle), first.dy >= 2,
                   let second = Self.offset(bridge, frame, middle, next), second.dy >= minimumShift {
                    try join(old, bridge, middle, match: first, minimumShift: 2, flushingPending: true)
                    guard let intermediate = previous else { throw StitchError.overlap }
                    try join(intermediate, frame, next, match: second, minimumShift: minimumShift,
                             flushingPending: false)
                    return
                }
            }
            // A short, verified reverse step at the bottom adds no new rows.
            if matches > 0, h == old.height,
               let reverse = Self.offset(frame, old, next, signature), reverse.dy <= h / 12 {
                // A backward frame is aligned but must not append or truncate rows.
                rememberDotSample(frame, origin: canvas.count / w - old.height - reverse.dy)
                return
            }
            skipped += 1
            consecutiveMisses += 1
            return
        }
        try join(old, frame, next, match: match, minimumShift: minimumShift, flushingPending: flushingPending)
    }

    private mutating func join(_ old: Frame, _ incoming: Frame, _ next: [Int], match: Match,
                               minimumShift: Int, flushingPending: Bool) throws {
        var frame = incoming
        let w = frame.width, h = frame.height
        // The final buffered frame precedes any trailing misses.
        let recovered = !flushingPending && consecutiveMisses > 0
        if !flushingPending { consecutiveMisses = 0 }
        let dy = match.dy
        let added = dy + h - old.height
        let base = canvas.count / w - old.height
        guard added > 0, dy >= minimumShift || h != old.height else {
            // The expensive overlap match has already succeeded. Reuse its exact
            // displacement without making another match or altering splice geometry.
            if dy > 0, h == old.height { rememberDotSample(incoming, origin: base + dy) }
            return
        }
        guard canvas.count + added * w <= min(14_000_000, 16000 * w) else { throw StitchError.limit }
        let newMasks = frame.overlays(cleanup, fixedDot: fixedDot)
        if cleanup.bar { frame.cleanScrollTrack() }
        guard var seam = match.seam(old, frame) else { throw StitchError.overlap }
        // A small final drift can put two copies of the button over one
        // another. Keep the already repaired canvas through the second copy.
        if flushingPending, matches > 0, let fixedDot, dy < Int(fixedDot.height),
            Int(fixedDot.maxY) + dy < old.height - h / 7 {
            seam = max(seam, Int(fixedDot.maxY) + dy)
        }
        // Ignore isolated misses bridged by a good overlap. Flag large jumps
        // after a miss, where little shared content remains to verify the join.
        if recovered && dy >= h / 2 { uncertainSeams.append(base + seam) }
        // Recover the confirmed dot in document coordinates before replacing the
        // tail. A third frame may expose pixels hidden in both earlier frames.
        var retained = [Int: UInt32]()
        if cleanup.dot, let fixedDot {
            let lower = dy + h / 7, upper = min(old.height - old.height / 7, dy + h - h / 7)
            if lower < upper {
                for y in lower..<max(lower, min(upper, seam)) {
                    for x in max(0, Int(fixedDot.minX))..<min(w, Int(fixedDot.maxX)) {
                        let index = (base + y) * w + x
                        if coveredDot.contains(index), !newMasks.contains(where: { $0.contains(CGPoint(x: x, y: y - dy)) }) {
                            canvas[index] = frame.pixels[(y - dy) * w + x]
                            coveredDot.remove(index)
                        }
                    }
                }
                let start = max(seam, lower, Int(fixedDot.minY) + dy)
                let end = min(upper, Int(fixedDot.maxY) + dy)
                for y in start..<max(start, end) {
                    for x in max(0, Int(fixedDot.minX))..<min(w, Int(fixedDot.maxX)) {
                        let index = (base + y) * w + x
                        if !coveredDot.contains(index) { retained[index] = canvas[index] }
                    }
                }
            }
            // Only the previous viewport can still overlap future frames. Older
            // unresolved pixels cannot be recovered by a later forward scroll.
            coveredDot = coveredDot.filter { $0 < (base + seam) * w && $0 >= (base + dy) * w }
        }
        canvas.removeLast((old.height - seam) * w)
        canvas.append(contentsOf: frame.pixels[((seam - dy) * w)...])
        Self.repair(old, frame, masks: masks, newMasks: newMasks, dy: dy, seam: seam) { first, index, pixel in
            canvas[(base + (first ? 0 : dy)) * w + index] = pixel
        }
        if cleanup.dot, let fixedDot {
            let start = max(seam - dy, 0, Int(fixedDot.minY))
            let end = min(h, Int(fixedDot.maxY))
            if start < end {
                for y in start..<end {
                    for x in max(0, Int(fixedDot.minX))..<min(w, Int(fixedDot.maxX)) {
                        let index = (base + dy + y) * w + x
                        if let pixel = retained[index] { canvas[index] = pixel }
                        else if y + dy < old.height - old.height / 7,
                                !masks.contains(where: { $0.contains(CGPoint(x: x, y: y + dy)) }) {
                            // The ordinary pair repair copied a visible source.
                            continue
                        } else { coveredDot.insert(index) }
                    }
                }
            }
        }
        if cleanup.dot, let fixedDot {
            // Earlier matched but uncommitted frames can expose different portions
            // of the new dot. Try the closest positions first and stop when clean.
            for sample in dotSamples.reversed() {
                if coveredDot.isEmpty { break }
                recoverDot(from: sample, width: w)
            }
            // An older band ending before the current dot cannot help a later
            // forward splice. Keep the remaining bands for a small final drift.
            let lower = base + dy + Int(fixedDot.minY)
            dotSamples.removeAll { $0.origin + $0.end <= lower }
        }
        previous = frame
        signature = next
        masks = newMasks
        matches += 1
    }

    static func repair(
        _ old: Frame, _ frame: Frame, masks: [CGRect], newMasks: [CGRect], dy: Int, seam: Int,
        write: (Bool, Int, UInt32) -> Void
    ) {
        let w = frame.width, h = frame.height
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
