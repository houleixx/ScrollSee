import CoreGraphics
import Foundation

struct Frame {
    let width: Int
    let height: Int
    var pixels: [UInt32]

    init(_ image: CGImage, targetWidth: Int? = nil, targetHeight: Int? = nil) throws {
        width = targetWidth ?? image.width
        height = targetHeight ?? Int((Double(image.height) * Double(width) / Double(image.width)).rounded())
        guard width >= 64, width <= 16000, height >= 16, height <= 16000, width * height <= 12_000_000 else {
            throw StitchError.size
        }
        pixels = Array(repeating: 0, count: width * height)
        let w = width
        let h = height
        try pixels.withUnsafeMutableBytes { bytes in
            guard
                let ctx = CGContext(
                    data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
                    bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { throw StitchError.unreadable }
            ctx.interpolationQuality = image.width == w && image.height == h ? .none : .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
    }

    func gray(_ x: Int, _ y: Int) -> Int {
        Self.luminance(pixels[y * width + x])
    }

    @inline(__always) private static func luminance(_ p: UInt32) -> Int {
        (Int(p & 255) + 2 * Int((p >> 8) & 255) + Int((p >> 16) & 255)) / 4
    }

    // Sample central columns only, leaving room for floating controls on either side.
    // Precompute the columns and access each row once (the resulting signature is unchanged).
    var signature: [Int] {
        sampleRows((0..<16).map { width * (5 + $0) / 25 })
    }

    var wideSignature: [Int] {
        sampleRows((0..<16).map { width * (2 * $0 + 1) / 32 })
    }

    private func sampleRows(_ columns: [Int]) -> [Int] {
        var rows = [Int]()
        rows.reserveCapacity(height * 16)
        for y in 0..<height {
            let base = y * width
            for x in columns {
                let i = base + x
                rows.append((Self.luminance(pixels[i - 1]) + Self.luminance(pixels[i])
                    + Self.luminance(pixels[i + 1])) / 3)
            }
        }
        return rows
    }

    func overlays(_ options: Cleanup, fixedDot: CGRect? = nil) -> [CGRect] {
        var masks = [CGRect]()
        let w = width
        let h = height
        if options.bar {
            // Narrow vertical runs with contrast on both sides.
            let d = max(2, w / 90)
            for x in stride(from: w - 2 * d, to: w - 1, by: max(1, d / 4)) {
                var start = 0
                for y in 0..<h {
                    let c = gray(x, y)
                    let l = gray(x - d, y)
                    let r = gray(min(w - 1, x + d), y)
                    if abs(l - r) > 26 || abs(c - l) < 30 || y == h - 1 {
                        if y - start > h / 45 && y - start < h / 2 {
                            masks.append(
                                CGRect(x: x - d, y: start - d, width: 2 * d + 1, height: y - start + 2 * d))
                        }
                        start = y + 1
                    }
                }
            }
        }
        if options.dot, let dot = fixedDot ?? assistiveTouchMask() { masks.append(dot) }
        return masks
    }

    // A scrollbar can stay in both frames or fall outside the overlap.
    // Only fill long narrow neutral runs on matching, flat side margins.
    // Keep the original masks so overlap repair still takes precedence.
    mutating func cleanScrollTrack() {
        let w = width
        guard w >= 200, height > w else { return }
        let pad = max(1, w / 500)
        let edge = w - max(1, w / 600) - 1
        let inner = w - max(6, w / 40)
        let minimum = max(12, w / 14)
        var start = 0
        var direction = 0
        func similar(_ a: UInt32, _ b: UInt32, tolerance: Int) -> Bool {
            for shift in [0, 8, 16] {
                if abs(Int((a >> shift) & 255) - Int((b >> shift) & 255)) > tolerance { return false }
            }
            return true
        }
        func stripe(_ y: Int) -> Int {
            let row = y * w
            let background = pixels[row + inner]
            guard similar(background, pixels[row + edge], tolerance: 14) else { return 0 }
            let base = gray(inner, y)
            var first = edge, last = inner, peak = 0
            for x in (inner + 1)..<edge {
                let delta = gray(x, y) - base
                if abs(delta) < 18 { continue }
                first = min(first, x)
                last = x
                if abs(delta) > abs(peak) { peak = delta }
            }
            guard abs(peak) >= 24, last - first + 1 <= max(3, w / 75),
                  (first + last) / 2 >= w - max(4, w / 60),
                  abs((first + last) / 2 - (w - max(2, w / 100))) <= max(1, w / 200) else { return 0 }
            let ink = pixels[row + (first + last) / 2]
            let r = Int(ink & 255), g = Int((ink >> 8) & 255), b = Int((ink >> 16) & 255)
            guard max(r, g, b) - min(r, g, b) < 38 else { return 0 }
            return peak.signum()
        }
        for y in 0...height {
            let next = y < height ? stripe(y) : 0
            if next == direction { continue }
            if direction != 0, y - start >= minimum, y - start < height * 9 / 10 {
                for line in max(0, start - pad)..<min(height, y + pad) {
                    let row = line * w
                    let background = pixels[row + inner]
                    guard similar(background, pixels[row + edge], tolerance: 14) else { continue }
                    if line < start || line >= y {
                        guard (inner...edge).allSatisfy({ similar(background, pixels[row + $0], tolerance: 30) })
                        else { continue }
                    }
                    for x in (inner + 1)..<edge { pixels[row + x] = background }
                }
            }
            start = y
            direction = next
        }
    }

    // Relative luminance keeps the dimmed button visible on dark backgrounds.
    // Sample around the whole centre, tolerating one noisy sector and a soft halo.
    private func assistiveTouchMask() -> CGRect? {
        let w = width, h = height
        for radius in stride(from: w / 12, through: max(3, w / 23), by: -max(1, w / 165)) {
            let step = max(1, radius / 6)
            let ring = (0..<16).map { i in
                let angle = Double(i) * .pi / 8
                return (Int((cos(angle) * Double(radius)).rounded()), Int((sin(angle) * Double(radius)).rounded()))
            }
            for edge in stride(from: radius, through: w / 7, by: step) {
                for x in [edge, w - 1 - edge] {
                    for y in stride(from: radius, to: h - radius, by: step) {
                        let c = gray(x, y)
                        guard c >= 72, c - gray(x, y - radius) >= 16, c - gray(x, y + radius) >= 16 else { continue }
                        let center = pixels[y * w + x]
                        let r = Int(center & 255), g = Int((center >> 8) & 255), b = Int((center >> 16) & 255)
                        guard max(r, g, b) - min(r, g, b) <= 44 else { continue }
                        var hits = 0
                        for (dx, dy) in ring {
                            if c - gray(x + dx, y + dy) >= 16 && abs(c - gray(x + dx / 3, y + dy / 3)) < 25 {
                                hits += 1
                            }
                        }
                        guard hits >= 15 else { continue }
                        let pad = max(w / 11, radius * 8 / 5)
                        return CGRect(x: x - pad, y: y - pad, width: 2 * pad + 1, height: 2 * pad + 1)
                    }
                }
            }
        }
        return nil
    }
}

extension Frame {
    // Look for a centred capsule in the system gesture area, including dimmed bars.
    mutating func removeHomeIndicator() {
        let w = width
        let h = height
        guard h > w, w >= 200 else { return }
        let mid = w / 2
        let pad = max(1, w / 340)
        for y in (h - w / 25)..<(h - w / 100) {
            let ink = gray(mid, y)
            guard abs(ink - gray(mid, h - w / 20)) >= 52 else { continue }
            func matches(_ x: Int, _ row: Int) -> Bool { abs(gray(x, row) - ink) < 30 }
            var left = mid
            var right = mid
            while left > w / 4 && matches(left - 1, y) { left -= 1 }
            while right < w * 3 / 4 && matches(right + 1, y) { right += 1 }
            let length = right - left + 1
            guard (w * 29 / 100...w * 41 / 100).contains(length), abs(left + right - w + 1) <= 2 * pad else {
                continue
            }
            var top = y
            var bottom = y
            while top > h - w / 18 && matches(mid, top - 1) { top -= 1 }
            while bottom < h - 1 && matches(mid, bottom + 1) { bottom += 1 }
            let thickness = bottom - top + 1
            guard thickness >= max(3, w * 8 / 1000), thickness <= w * 19 / 1000,
                h - bottom - 1 >= w / 80, h - bottom - 1 <= w / 32,
                y == (top + bottom) / 2
            else { continue }
            // Sample outside both the antialiased rim and JPEG ringing.
            let margin = max(4, (w + 99) / 100)
            let start = left - margin
            let end = right + margin
            let above = top - margin - 1
            let below = min(h - 1, bottom + margin + 1)
            guard below > bottom + 1, abs(ink - gray(mid, above)) >= 52 else { continue }
            let interior = (left + thickness)...(right - thickness)
            guard interior.allSatisfy({ matches($0, y) }),
                !matches(left, top) || !matches(left, bottom),
                !matches(right, top) || !matches(right, bottom)
            else { continue }
            // Require a solid core but allow fractional coverage on the first and last rows.
            guard ((top + 1)..<bottom).allSatisfy({ row in
                interior.allSatisfy { matches($0, row) }
            }) else { continue }

            // Reject lettering, separators and sharp colour boundaries crossing the repair.
            func smooth(_ a: UInt32, _ b: UInt32, tolerance: Int) -> Bool {
                for shift in [0, 8, 16] {
                    if abs(Int((a >> shift) & 255) - Int((b >> shift) & 255)) > tolerance { return false }
                }
                return true
            }
            let sign = ink > gray(mid, above) ? 1 : -1
            let quiet = (start...end).allSatisfy { x in
                let upper = above * w + x
                let lower = below * w + x
                return smooth(pixels[upper], pixels[lower], tolerance: 32)
                    && smooth(pixels[upper], pixels[upper - 1], tolerance: 18)
                    && smooth(pixels[lower], pixels[lower - 1], tolerance: 18)
                    && (x < left || x > right || (ink - gray(x, above)) * sign > 42)
            }
            guard quiet, ((above + 1)...below).allSatisfy({ row in
                let i = row * w
                return smooth(pixels[i + start], pixels[i + start - w], tolerance: 18)
                    && smooth(pixels[i + end], pixels[i + end - w], tolerance: 18)
            }) else { continue }

            // Interpolate each RGB channel along the column to preserve gentle gradients.
            let span = below - above
            for x in start...end {
                let a = pixels[above * w + x], b = pixels[below * w + x]
                for row in (above + 1)..<below {
                    // Keep sharp details outside the capsule. Only soft halos belong to the margin.
                    if row < top - pad || row > bottom + pad || x < left - pad || x > right + pad {
                        let near = row <= y ? a : b
                        guard smooth(pixels[row * w + x], near, tolerance: 86) else { continue }
                    }
                    var color = a & 0xff00_0000
                    for shift in [0, 8, 16] {
                        let first = Int((a >> shift) & 255)
                        let last = Int((b >> shift) & 255)
                        let value = (first * (below - row) + last * (row - above) + span / 2) / span
                        color |= UInt32(value) << shift
                    }
                    pixels[row * w + x] = color
                }
            }
            return
        }
    }
}

extension Frame {
    private static func distance(_ a: UInt32, _ b: UInt32) -> Int {
        max(abs(Int(a & 255) - Int(b & 255)),
            abs(Int((a >> 8) & 255) - Int((b >> 8) & 255)),
            abs(Int((a >> 16) & 255) - Int((b >> 16) & 255)))
    }

    // Screen recordings may already contain a rounded screen mask. Check both
    // contours before changing pixels, but sample each side independently.
    mutating func squareTopCorners() {
        let limit = min(width / 5, height / 4)
        let minimum = max(5, width / 100)
        guard limit > minimum else { return }

        guard Self.distance(pixels[0], pixels[width - 1]) <= 16 else { return }

        func contour(start: Int, step: Int) -> [Int]? {
            let mask = pixels[start]
            var spans = [Int]()
            for y in 0..<limit {
                let row = start + y * width
                var x = 0
                while x < limit && Self.distance(pixels[row + x * step], mask) <= 12 { x += 1 }
                if x == 0 { break }
                guard x < limit, x <= (spans.last ?? x) + 2 else { return nil }
                spans.append(x)
            }
            // Reject straight borders, rectangular blocks and diagonal cuts.
            let h = spans.count
            guard h >= minimum, h < limit, let w = spans.first, w >= minimum,
                abs(w - h) <= max(3, max(w, h) / 3),
                spans[h / 2] * 5 < w * 2, spans[h / 4] * 4 < w * 3 else { return nil }
            return spans
        }
        guard let left = contour(start: 0, step: 1),
            let right = contour(start: width - 1, step: -1) else { return }
        let tolerance = max(3, max(left.count, right.count) / 5)
        guard abs(left.count - right.count) <= tolerance,
            zip(left, right).allSatisfy({ abs($0 - $1) <= tolerance }) else { return }

        // Step diagonally past the antialiased edge. Near the top the fringe
        // can be several pixels wide, even though it is only one pixel tall.
        for (start, step, spans) in [(0, 1, left), (width - 1, -1, right)] {
            for y in 0..<(spans.count + spans.count / 3 + 3) {
                let row = start + y * width
                let inset = y < spans.count ? spans[y] : 0
                let background = pixels[row + 2 * width + (inset + 2) * step]
                var end = inset
                if inset == 0, Self.distance(pixels[row], background) <= 5 { break }
                let fringe = y == 0 ? spans.count / 3 + 3 : 5
                while end < inset + fringe && Self.distance(pixels[row + end * step], background) > 5 {
                    end += 1
                }
                for x in 0..<end { pixels[row + x * step] = background }
            }
        }
    }
}

extension Frame {
    // A recording transition can leave a thin wallpaper strip running
    // down the left edge beyond the rounded corner. Only extend a flat
    // margin over a sustained blue fringe connected to that corner.
    mutating func repairRecordingEdge() {
        guard width >= 200, height >= width * 19 / 10 else { return }
        let inset = max(2, width / 125)
        let first = 165 * width / 1000
        let startLimit = first + max(3, width / 80)
        var start = first
        var end = first
        var blueRows = 0
        var varies = false
        for y in first..<height {
            let row = y * width
            let background = pixels[row + inset + inset / 2]
            let flat = (inset...2 * inset).allSatisfy { Self.distance(pixels[row + $0], background) <= 14 }
            let edge = pixels[row]
            if !flat || Self.distance(edge, background) < 12 {
                if end > start || y >= startLimit { break }
                start = y + 1
                continue
            }
            if Self.distance(edge, pixels[start * width]) > 12 { varies = true }
            let blue = Int((edge >> 16) & 255) - Int(edge & 255)
            let tint = Int((background >> 16) & 255) - Int(background & 255)
            if blue - tint > 16 { blueRows += 1 }
            end = y + 1
        }
        guard varies, end - start >= width / 5, blueRows * 3 >= end - start else { return }
        for y in start..<end {
            let row = y * width
            let color = pixels[row + inset + inset / 2]
            for x in 0..<inset { pixels[row + x] = color }
        }
    }

    // During app switching, ReplayKit can include the wallpaper around the
    // status bar. Use its interior color, never sample the wallpaper itself.
    mutating func fillStatusBarCorners() {
        guard height >= width * 19 / 10 else { return }
        repairRecordingEdge()
        let color = pixels[(width / 80) * width + width / 5]
        // The transition may leave wallpaper across the full edge above the icons.
        for i in 0..<((width / 100) * width) { pixels[i] = color }
        // Fixed safe margins in thousandths of the screen width. Narrow the
        // fill before the clock and cellular icons, leaving those pixels intact.
        let margins = [
            (0, 175), (5, 116), (10, 94), (20, 67), (30, 50), (40, 40),
            (50, 32), (65, 23), (80, 16), (100, 10), (125, 6), (165, 4)
        ]
        for ((start, a), (end, b)) in zip(margins, margins.dropFirst()) {
            for y in (start * width / 1000)..<(end * width / 1000) {
                let t = max(0, y * 1000 - start * width)
                let inset = (a * width - (a - b) * t / (end - start) + 999) / 1000
                for x in 0..<inset {
                    pixels[y * width + x] = color
                    pixels[(y + 1) * width - 1 - x] = color
                }
            }
        }
    }
}

extension Frame {
    // AssistiveTouch stays in screen coordinates as content moves. Compare
    // radial contrast across samples so individual avatars cannot win by size.
    static func stationaryDot(in samples: [Frame], width: Int, height: Int) -> CGRect? {
        guard let sample = samples.first, samples.count >= 3 else { return nil }
        let w = sample.width, h = sample.height
        guard h > w, samples.allSatisfy({ $0.width == w && $0.height == h }) else { return nil }
        let radius = w / 14
        let ring = (0..<16).map { i in
            let a = Double(i) * .pi / 8
            return (Int((cos(a) * Double(radius)).rounded()), Int((sin(a) * Double(radius)).rounded()))
        }
        var best = 0
        var weakBest = 0
        var weakCenter = (0, 0)
        var center = (0, 0)
        for edge in (w * 7 / 100)...(w * 13 / 100) {
            for x in [edge, w - edge - 1] {
                for y in stride(from: radius, to: h - radius, by: 2) {
                    var score = 0
                    var votes = 0
                    var weakVotes = 0, weakScore = 0
                    for frame in samples {
                        let c = frame.gray(x, y)
                        guard c >= 58 else { continue }
                        let pixel = frame.pixels[y * w + x]
                        let r = Int(pixel & 255), g = Int((pixel >> 8) & 255), b = Int((pixel >> 16) & 255)
                        guard max(r, g, b) - min(r, g, b) <= 36 else { continue }
                        var hits = 0, weakHits = 0
                        for (dx, dy) in ring {
                            let inner = frame.gray(x + dx / 3, y + dy / 3)
                            let outer = frame.gray(x + dx * 4 / 5, y + dy * 4 / 5)
                            if abs(inner - c) < 36 && inner - outer > 12 { hits += 1 }
                            if abs(inner - c) < 20 && inner - outer >= 7 { weakHits += 1 }
                        }
                        if hits >= 10 { votes += 1; score += hits - 8 }
                        if weakHits >= 13 { weakVotes += 1; weakScore += weakHits }
                    }
                    if votes >= max(3, samples.count / 2 + 1), score > best {
                        best = score
                        center = (x, y)
                    }
                    // Dimmed AssistiveTouch has a weaker ring. Require almost
                    // every sample and a more complete radial pattern for it.
                    if weakVotes >= max(3, (samples.count * 3 + 3) / 4), weakScore > weakBest {
                        weakBest = weakScore
                        weakCenter = (x, y)
                    }
                }
            }
        }
        guard best > 0 || weakBest > 0 else { return nil }
        if best == 0 { center = weakCenter }
        let pad = width / 10
        return CGRect(x: center.0 * width / w - pad, y: center.1 * height / h - pad,
                      width: 2 * pad + 1, height: 2 * pad + 1)
    }
}
