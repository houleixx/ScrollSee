import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import ScrollSeeCore

private func sample(_ offset: Int, width: Int = 240, flat: Bool = false) throws -> Frame {
    let ctx = try #require(
        CGContext(
            data: nil, width: width, height: 480, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: 480))
    var frame = try Frame(try #require(ctx.makeImage()))
    if flat { return frame }
    for y in 48..<432 {
        let line = y + offset
        for x in 40..<200 where (line % 19 < 12) && (x * (line / 19 + 1) % 137 < 68) {
            frame.pixels[y * width + x] = 0
        }
    }
    return frame
}

@Test(arguments: [8, 70, 119, 180, 230])
func stitchWithFixedBars(shift: Int) throws {
    var stitch = Stitcher()
    try stitch.append(sample(0))
    try stitch.append(sample(shift))
    try stitch.append(sample(shift))
    let image = try stitch.image()
    #expect(image.height == 480 + shift)
    #expect(stitch.matches == 1)
    let output = try Frame(image)
    let end = try sample(shift)
    #expect(output.gray(61, shift + 203) == end.gray(61, 203))
}

@Test func noInventedOverlap() throws {
    var stitch = Stitcher()
    try stitch.append(sample(0, flat: true))
    try stitch.append(sample(0, flat: true))
    #expect(stitch.matches == 0)
    #expect(throws: StitchError.size) { try stitch.append(sample(0, width: 241)) }
}

@Test(arguments: [false, true], [false, true]) func cleanupUsesRealPixels(bar: Bool, dot: Bool) throws {
    var a = try sample(0)
    var b = try sample(120)
    for y in 202...260 {
        for x in 236...238 { a.pixels[y * 240 + x] = 0 }
    }
    for y in 198...242 {
        for x in 0...44 {
            let d = (x - 22) * (x - 22) + (y - 220) * (y - 220)
            if d < 21 * 21 && d > 10 * 10 {
                a.pixels[y * 240 + x] = 0
                b.pixels[y * 240 + x] = 0
            }
        }
    }
    do {
        var stitch = Stitcher(Cleanup(bar: bar, dot: dot))
        try stitch.append(a)
        try stitch.append(b)
        let output = try Frame(try stitch.image())
        #expect(output.gray(237, 222) == (bar ? 255 : 0))
        #expect(output.gray(6, 220) == (dot ? 255 : 0))
        #expect(output.gray(6, 340) == (dot ? 255 : 0))
    }
}

@Test func importAndExport() async throws {
    var photos = [Data]()
    for offset in [0, 100, 200] {
        var stitch = Stitcher()
        try stitch.append(sample(offset))
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try stitch.image(), nil)
        #expect(CGImageDestinationFinalize(destination))
        photos.append(data as Data)
    }
    let (image, skipped) = try await Source.photos(photos).render(Cleanup())
    #expect(image.height == 680)
    #expect(skipped == 0)
}

@Test func corruptPhotoIsRejected() async {
    await #expect(throws: StitchError.unreadable) {
        _ = try await Source.photos([Data([0, 1, 2])]).render(Cleanup())
    }
}

@Test func unrelatedScreensAreRejected() throws {
    var stitch = Stitcher()
    try stitch.append(sample(0))
    try stitch.append(sample(740))
    #expect(stitch.matches == 0)
    #expect(stitch.skipped == 1)
}

@Test(arguments: [false, true], [false, true])
func translucentDotWithShadow(right: Bool, dark: Bool) throws {
    let x = right ? 217 : 22
    func page(_ shift: Int, dot: Bool) throws -> Frame {
        var frame = try sample(shift)
        let background: UInt32 = dark ? 0x00242424 : 0x00ffffff
        let center: UInt32 = dark ? 0x00747474 : 0x00eeeeee
        let ring: UInt32 = dark ? 0x00434343 : 0x00d3d3d3
        for y in 0..<480 {
            for col in (x - 22)...(x + 22) {
                let dx = col - x, dy = y - 224
                let p = y * 240 + col
                frame.pixels[p] = (y + shift) % 35 == 0 ? 0x00777777 : background
                if dot {
                    if dx * dx + dy * dy <= 22 * 22 { frame.pixels[p] = 0x00838383 }
                    if dx * dx + dy * dy <= 18 * 18 { frame.pixels[p] = ring }
                    if dx * dx + dy * dy <= 11 * 11 { frame.pixels[p] = center }
                }
            }
        }
        return frame
    }
    var stitch = Stitcher(Cleanup(bar: false))
    try stitch.append(page(0, dot: true))
    try stitch.append(page(96, dot: true))
    let clean = try Frame(stitch.image())
    let expected = try page(0, dot: false)
    for y in 202...246 {
        let start = y * 240 + x - 22
        #expect(clean.pixels[start..<(start+45)].map { $0 & 0xffffff } == expected.pixels[start..<(start+45)].map { $0 & 0xffffff })
    }
    #expect(clean.gray(x, 320) == expected.gray(x, 320))
}

@Test func reviewOnlyUncertainJoinsAndUnresolvedTail() throws {
    var stitch = Stitcher()
    var unrelated = try sample(0)
    unrelated.pixels = Array(repeating: 0, count: unrelated.pixels.count)
    try stitch.append(sample(0))
    try stitch.append(sample(70))
    for _ in 0..<3 { try stitch.append(unrelated) }
    #expect(stitch.skipped == 3)
    try stitch.append(sample(150))
    #expect(stitch.reviewRows.isEmpty)
    try stitch.append(unrelated)
    try stitch.append(sample(400))
    #expect(stitch.reviewRows == [515])
    try stitch.append(unrelated)
    #expect(stitch.reviewRows == [515])
    try stitch.append(unrelated)
    #expect(stitch.reviewRows == [515, 879])
}

@Test(arguments: [0, 255])
func topCornersFollowLocalBackground(mask: Int) throws {
    var frame = try sample(0, flat: true)
    func color(_ gray: Int) -> UInt32 { UInt32(gray) * 0x010101 }
    for y in 0..<44 {
        for x in 0..<frame.width {
            let edge = min(x, frame.width - x - 1)
            let dx = Double(max(0, 36 - edge)) / 36
            let dy = Double(max(0, 36 - y)) / 36
            let outside = pow(dx, 3) + pow(dy, 3) > 1
            let background = (x < 120 ? 35 : 168) + y
            frame.pixels[y * frame.width + x] = color(outside ? mask : background)
        }
    }
    let original = frame.pixels
    frame.squareTopCorners()
    for y in 0..<36 {
        for x in 0..<36 {
            #expect(abs(frame.gray(x, y) - (35 + y)) <= 3)
            #expect(abs(frame.gray(239 - x, y) - (168 + y)) <= 3)
        }
    }
    #expect(frame.pixels.dropFirst(36 * 240) == original.dropFirst(36 * 240))
}

@Test func statusBarColorCoversDifferentWallpapersWithoutHidingIcons() throws {
    var frame = try sample(0, flat: true)
    let background: UInt32 = 0x21191a
    frame.pixels = Array(repeating: background, count: frame.pixels.count)
    for y in 0..<29 {
        for x in 0..<29 where (29 - x) * (29 - x) + (29 - y) * (29 - y) > 29 * 29 {
            frame.pixels[y * 240 + x] = 0x550e04
            frame.pixels[y * 240 + 239 - x] = 0x723509
        }
    }
    // A transition can also leave a blue strip across the middle of the top edge.
    for i in 0..<(2 * frame.width) { frame.pixels[i] = 0x550e04 }
    let icons = [3 * 240 + 120, 11 * 240 + 23, 11 * 240 + 221, 45 * 240]
    for i in icons { frame.pixels[i] = 0xffffff }
    frame.fillStatusBarCorners()
    #expect(icons.allSatisfy { frame.pixels[$0] == 0xffffff })
    #expect(frame.pixels.allSatisfy { $0 == background || $0 == 0xffffff })
}

@Test func fixedButtonSurvivesBusyBackgroundAndFinalDrift() throws {
    func page(_ offset: Int, dot: Bool) throws -> Frame {
        var frame = try sample(offset)
        func circle(_ x: Int, _ y: Int) {
            for row in (y - 16)...(y + 16) {
                for col in (x - 16)...(x + 16) {
                    let distance = (col - x) * (col - x) + (row - y) * (row - y)
                    if distance <= 16 * 16 {
                        frame.pixels[row * 240 + col] = distance < 9 * 9 ? 0xdddddd : 0x777777
                    }
                }
            }
        }
        circle(22, 400 - offset)
        if dot { circle(218, 250) }
        return frame
    }
    let offsets = [0, 76, 152, 228, 238]
    let samples = try offsets.map { try page($0, dot: true) }
    let mask = try #require(Frame.stationaryDot(in: samples, width: 240, height: 480))
    #expect(mask.contains(CGPoint(x: 218, y: 250)))
    let originals = try offsets.map { try page($0, dot: false) }
    #expect(Frame.stationaryDot(in: originals, width: 240, height: 480) == nil)
    var stitch = Stitcher(Cleanup(bar: false), fixedDot: mask)
    for (index, frame) in samples.enumerated() {
        try stitch.append(frame, flushingPending: index == samples.count - 1)
    }
    let result = try Frame(stitch.image())
    #expect(result.height == 718)
    for offset in offsets {
        let start = (offset + 250) * 240 + 218
        #expect(result.gray(218, offset + 250) == 255)
        #expect(result.pixels[start - 8...start + 8].allSatisfy { $0 & 0xffffff == 0xffffff })
    }
}

@Test(arguments: [false, true], [false, true])
func longScrollTrackOutsideOverlap(enabled: Bool, dark: Bool) throws {
    let bg: UInt32 = dark ? 0 : 0xffffff
    var pixels = [UInt32](repeating: bg, count: 390 * 844)
    for y in 110..<680 {
        for x in 385...387 { pixels[y * 390 + x] = 0x919191 }
    }
    for y in 700..<795 { pixels[y * 390 + 386] = 0xff0000 }
    for y in 800..<808 { pixels[y * 390 + 386] = 0x919191 }
    let input = try Frame(Stitcher.image(pixels, width: 390))
    var stitch = Stitcher(Cleanup(bar: enabled, dot: false))
    try stitch.append(input)
    let result = try Frame(stitch.image())
    let expected = enabled ? (dark ? 0 : 255) : 145
    #expect((110..<680).allSatisfy { result.gray(386, $0) == expected })
    #expect(result.gray(386, 720) == input.gray(386, 720))
    #expect(result.gray(386, 805) == input.gray(386, 805))
}

@Test func recordingEdgeOnlyRepairsLongFringeOnFlatMargin() throws {
    var frame = try sample(0, flat: true)
    frame.pixels = Array(repeating: 0, count: frame.width * frame.height)
    for y in 39..<315 {
        frame.pixels[y * 240] = y < 187 ? 0x461810 : 0x653020
        frame.pixels[y * 240 + 1] = 0x1e0804
        frame.pixels[y * 240 + 8] = 0xffffff
    }
    let original = frame.pixels
    frame.fillStatusBarCorners()
    for y in 39..<315 {
        #expect(frame.pixels[y * 240] == 0)
        #expect(frame.pixels[y * 240 + 1] == 0)
        #expect(frame.pixels[y * 240 + 8] == 0xffffff)
    }
    // Preserve a solid rule, a short accent and a textured margin.
    for variant in 0...2 {
        frame.pixels = original
        for y in 39..<315 {
            if variant == 0 { frame.pixels[y * 240] = 0xff0000 }
            if variant == 1 && y > 70 { frame.pixels[y * 240] = 0 }
            if variant == 2 { frame.pixels[y * 240 + 4] = 0xffffff }
        }
        let before = frame.pixels
        frame.fillStatusBarCorners()
        #expect(frame.pixels == before)
    }
}
