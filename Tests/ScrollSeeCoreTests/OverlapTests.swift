import Foundation
import ImageIO
import Testing
@testable import ScrollSeeCore

// Unique row IDs in the left margin, with independently repeating rows in the body.
private func page(_ offset: Int, period: Int = 10000, margin: Bool = true,
                  clock: Bool = false, message: Bool = false, bars: Int = 0) throws -> Data {
    var pixels = [UInt32]()
    for y in 0..<800 {
        for x in 0..<400 {
            let row = (y + offset) % (x < 60 && margin ? 10000 : period)
            var v = (row * 9311 + x * 33 + row * x * 47 + row * row * 19) % 65521 % 251
            if period == 1 && x >= 60 { v = 255 }
            if y < bars || y >= 800 - bars { v = x % 251 }
            if y < 56 && bars == 0 {
                v = 255
                if (15..<30).contains(y), (40..<92).contains(x) || (288..<365).contains(x) { v = 0 }
                if clock && (15..<30).contains(y) && (75..<80).contains(x) { v = 255 }
            }
            if clock && bars > 0 && (15..<30).contains(y) && (75..<80).contains(x) { v = 255 }
            if message && y > 740 && x < 100 { v = 0 }
            pixels.append(UInt32(v) * 0x010101)
        }
    }
    let bytes = NSMutableData()
    let dest = try #require(CGImageDestinationCreateWithData(bytes, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(dest, try Stitcher.image(pixels, width: 400), nil)
    try #require(CGImageDestinationFinalize(dest))
    return bytes as Data
}

@Test(arguments: [1, 40, 100, 10000])
func recoverUsingMargin(period: Int) throws {
    let inputs = try [0, 280].map { try page($0, period: period) }
    let strip = try PhotoStrip(inputs, direction: .vertical, cleanup: Cleanup())
    #expect(strip.unmatched == 0)
    let result = try Frame(strip.image())
    try #require(result.height == 1080)
    let last = try Frame(strip.images[1])
    #expect(result.gray(35, 910) == last.gray(35, 630))
}

@Test func ambiguousPeriodPreservesBothImages() throws {
    let inputs = try [0, 280].map { try page($0, period: 100, margin: false) }
    let strip = try PhotoStrip(inputs, direction: .vertical, cleanup: Cleanup())
    #expect(strip.unmatched == 1)
    #expect(try strip.image().height == 1600)
}

@Test(arguments: [480, 560, 600])
func shortPhotoOverlap(shift: Int) throws {
    let inputs = try [0, shift].map { try page($0) }
    let strip = try PhotoStrip(inputs, direction: .vertical, cleanup: Cleanup())
    #expect(try strip.image().height == 800 + shift)
}

@Test func tallFixedBars() throws {
    let inputs = try [0, 280].map { try page($0, bars: 165) }
    let strip = try PhotoStrip(inputs, direction: .vertical, cleanup: Cleanup())
    #expect(try strip.image().height == 1080)
}

@Test func preserveNewMessage() throws {
    let inputs = try [page(0), page(0, clock: true), page(0, clock: true, message: true)]
    let strip = try PhotoStrip(inputs, direction: .vertical, cleanup: Cleanup())
    #expect(strip.duplicates == 1)
    #expect(strip.unmatched == 1)
    #expect(try strip.image().height == 1600)
}

@Test func bridgeSmallBufferedStep() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    for (index, offset) in [0, 200, 300, 740].enumerated() {
        try page(offset).write(to: folder.appendingPathComponent("\(index).png"))
    }
    let result = try await Source.recording(folder).renderForReview(Cleanup())
    #expect(result.image.height == 1540)
    #expect(result.skipped == 0)
}

@Test func legacyCutsKeepClockVariants() async throws {
    let inputs = try [page(0), page(0, clock: true)]
    let strip = try await PhotoStrip.prepare(inputs, direction: .vertical, cleanup: Cleanup(), cutCount: 2)
    #expect(strip.images.count == 2)
    #expect(try strip.image([0..<500, 500..<800]).height == 800)
}

@Test func locateUnresolvedSeam() throws {
    let inputs = try [page(0), page(200), page(200, message: true)]
    let strip = try PhotoStrip(inputs, direction: .vertical, cleanup: Cleanup())
    #expect(!strip.needsReview(at: 0, cuts: strip.automatic))
    #expect(strip.needsReview(at: 1, cuts: strip.automatic))
    var cuts = strip.automatic
    cuts[2] = 120..<800
    #expect(!strip.needsReview(at: 1, cuts: cuts))
}

@Test func ignoreSmallReverseStep() throws {
    let strip = try PhotoStrip([page(0), page(200), page(175), page(170)], direction: .horizontal, cleanup: Cleanup())
    var stitch = Stitcher()
    for image in strip.images { try stitch.append(Frame(image)) }
    #expect(stitch.reviewRows.isEmpty)
    #expect(try stitch.image().height == 1000)
}

@Test func cutAvoidsChangedRows() throws {
    let strip = try PhotoStrip([page(0), page(200)], direction: .horizontal, cleanup: Cleanup())
    let old = try Frame(strip.images[0])
    var next = try Frame(strip.images[1])
    for y in 294...306 {
        for x in 100..<200 { next.pixels[y * next.width + x] = 0 }
    }
    let match = try #require(Stitcher.offset(old, next, old.signature, next.signature))
    #expect(match.dy == 200)
    let seam = try #require(match.seam(old, next))
    #expect(!(494...507).contains(seam))
    let later = try #require(match.seam(old, next, after: 520))
    #expect(later > 520)
}

@Test func cornerChangeWithoutStatusIsKept() throws {
    let strip = try PhotoStrip([page(0, bars: 80), page(0, clock: true, bars: 80)],
                               direction: .vertical, cleanup: Cleanup())
    #expect(strip.duplicates == 0)
    #expect(strip.images.count == 2)
}

@Test func stationaryDotDoesNotReplacePreviouslyRecoveredPixels() throws {
    let rectangle = CGRect(x: 355, y: 390, width: 35, height: 60)
    let strip = try PhotoStrip([page(0), page(30), page(60)], direction: .horizontal, cleanup: Cleanup())
    // PhotoStrip horizontal joins normalize to a common height without changing
    // the source pixels. Synthesize the same screen-attached mask in each view.
    let originals = try strip.images.map { try Frame($0) }
    var stitch = Stitcher(Cleanup(bar: false), fixedDot: rectangle)
    for var frame in originals {
        for y in 390..<450 {
            for x in 355..<390 { frame.pixels[y * frame.width + x] = 0x00bebebe }
        }
        try stitch.append(frame)
    }
    let image = try Frame(stitch.image())
    try #require(image.height == 860)
    for y in 390..<510 {
        for x in 355..<390 {
            let source = y < 450 ? originals[2].gray(x, y - 60) : originals[0].gray(x, y)
            #expect(image.gray(x, y) == source)
        }
    }
}

@Test func detectDimStationaryControl() throws {
    let w = 200, h = 400, cx = 179, cy = 270
    var frames = [Frame]()
    for step in 0..<5 {
        var pixels = [UInt32](repeating: 0x00f9f9f9, count: w * h)
        for y in 0..<h {
            pixels[y * w + 75] = UInt32((y + step * 31) % 180) * 0x010101
        }
        for y in (cy - 14)...(cy + 14) {
            for x in (cx - 14)...(cx + 14) {
                let d = (x - cx) * (x - cx) + (y - cy) * (y - cy)
                if d <= 14 * 14 { pixels[y * w + x] = (d <= 7 * 7 ? 0x00ededed : 0x00e1e1e1) }
            }
        }
        frames.append(try Frame(Stitcher.image(pixels, width: w)))
    }
    let mask = try #require(Frame.stationaryDot(in: frames, width: w, height: h))
    #expect(mask.contains(CGPoint(x: cx, y: cy)))
    #expect(mask.contains(CGPoint(x: cx, y: cy + 13)))
}

@Test(arguments: [false, true])
func recoverDotFromUncommittedOrReverseFrame(reverse: Bool) throws {
    let rect = CGRect(x: 355, y: 520, width: 35, height: 60)
    let offsets = reverse ? [0, 135, 75] : [0, 55, 135]
    let input = try PhotoStrip(offsets.map { try page($0) }, direction: .horizontal,
                               cleanup: Cleanup(bar: false, dot: false))
    let originals = try input.images.map { try Frame($0) }
    var stitch = Stitcher(Cleanup(bar: false), fixedDot: rect)
    for var frame in originals {
        for y in 520..<580 {
            for x in 355..<390 { frame.pixels[y * frame.width + x] = 0x00bebebe }
        }
        try stitch.append(frame, minimumShift: 800 / 7)
    }
    let result = try Frame(stitch.image())
    try #require(result.height == 935)
    #expect(stitch.matches == 1)
    #expect(stitch.skipped == 0)
    let final = originals[reverse ? 1 : 2]
    // A 135-row splice alone cannot recover the bottom of this mask: the
    // corresponding source lies in the excluded footer. The intermediate or
    // reverse frame supplies real, unmasked pixels at that position.
    for y in 520..<580 {
        for x in 355..<390 {
            #expect(result.gray(x, y + 135) == final.gray(x, y))
        }
    }
}
