import CoreGraphics
import Foundation

struct Frame {
    let width: Int
    let height: Int
    var pixels: [UInt32]

    init(_ image: CGImage, targetWidth: Int? = nil, targetHeight: Int? = nil) throws {
        width = targetWidth ?? image.width
        height = targetHeight ?? Int((Double(image.height) * Double(width) / Double(image.width)).rounded())
        guard width >= 64, height >= 16, height <= 16000, width * height <= 12_000_000 else {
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
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
    }

    func gray(_ x: Int, _ y: Int) -> Int {
        let p = pixels[y * width + x]
        return (Int(p & 255) + 2 * Int((p >> 8) & 255) + Int((p >> 16) & 255)) / 4
    }

    // Sample central columns only, leaving room for floating controls on either side.
    var signature: [Int] {
        var rows = [Int]()
        rows.reserveCapacity(height * 16)
        for y in 0..<height {
            for i in 0..<16 {
                let x = width * (5 + i) / 25
                rows.append((gray(x - 1, y) + gray(x, y) + gray(x + 1, y)) / 3)
            }
        }
        return rows
    }

    func overlays(_ options: Cleanup) -> [CGRect] {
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
        if options.dot, let dot = assistiveTouchMask() { masks.append(dot) }
        return masks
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
    // Limit repairs to the system gesture area. Never cover a textured background.
    mutating func removeHomeIndicator() {
        let w = width
        let h = height
        guard h > w, w >= 200 else { return }
        let mid = w / 2
        let pad = max(1, w / 340)
        for y in (h - w / 25)..<(h - w / 100) {
            let ink = gray(mid, y)
            guard ink < 60 || ink > 195 else { continue }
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
            let start = left - 2 * pad
            let end = right + 2 * pad
            let above = top - pad - 1
            let below = bottom + pad + 1
            guard below < h, abs(ink - gray(mid, above)) > 110 else { continue }
            // Require solid centre, curved ends and a quiet border on all four sides.
            let interior = (left + thickness)...(right - thickness)
            let solid = (top...bottom).allSatisfy { row in interior.allSatisfy { matches($0, row) } }
            guard solid,
                !matches(left, top) || !matches(right, top) || !matches(left, bottom) || !matches(right, bottom)
            else { continue }
            let background = gray(mid, above)
            func plain(_ x: Int, _ row: Int) -> Bool { abs(gray(x, row) - background) < 16 }
            guard (start...end).allSatisfy({ plain($0, above) && plain($0, below) }),
                (above...below).allSatisfy({ plain(start, $0) && plain(end, $0) })
            else { continue }
            for row in (above + 1)..<below {
                for x in start...end {
                    pixels[row * w + x] = pixels[(row <= y ? above : below) * w + x]
                }
            }
            return
        }
    }
}
