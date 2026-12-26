import CoreGraphics
import Foundation

struct Frame {
    let width: Int
    let height: Int
    var pixels: [UInt32]

    init(_ image: CGImage, targetWidth: Int? = nil) throws {
        width = targetWidth ?? image.width
        height = Int((Double(image.height) * Double(width) / Double(image.width)).rounded())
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
        if options.dot {
            // AssistiveTouch-style bright centre surrounded by a dark ring.
            for radius in stride(from: w / 12, through: w / 20, by: -max(1, w / 140)) {
                let step = max(2, radius / 6)
                let ring = (0..<12).map { i in
                    let angle = Double(i) * .pi / 6
                    return (Int(cos(angle) * Double(radius)), Int(sin(angle) * Double(radius)))
                }
                for x in stride(from: radius, to: w / 8, by: step).flatMap({ [$0, w - 1 - $0] }) {
                    for y in stride(from: radius, to: h - radius, by: step) where gray(x, y) > 145 {
                        let c = gray(x, y)
                        if ring.allSatisfy({ dx, dy in
                            c - gray(x + dx, y + dy) > 32 && abs(c - gray(x + dx / 3, y + dy / 3)) < 30
                        }) {
                            let side = radius * 3
                            masks.append(CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side))
                            return masks
                        }
                    }
                }
            }
        }
        return masks
    }
}
