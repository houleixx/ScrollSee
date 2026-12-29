import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Testing
@testable import ScrollSeeCore

@Test func exactWebTilesKeepEveryRow() throws {
    let width = 80, height = 100
    let pixels = (0..<(width * height)).map { i in
        UInt32((i / width) * 0x010101)
    }
    let full = try Stitcher.image(pixels, width: width)
    let first = try #require(full.cropping(to: CGRect(x: 0, y: 0, width: width, height: 60)))
    let last = try #require(full.cropping(to: CGRect(x: 0, y: 40, width: width, height: 60)))
    let composer = try WebTileComposer(width: width, height: height)
    try composer.append(first, at: 0)
    #expect(composer.written == 60)
    #expect(throws: StitchError.overlap) { try composer.image() }
    #expect(throws: StitchError.size) { try composer.append(last, at: 61) }
    try composer.append(last, at: 40)
    let result = try Frame(composer.image())
    let expected = try Frame(full)
    #expect(result.width == width && result.height == height)
    #expect(result.pixels.map { $0 & 0xffffff } == expected.pixels.map { $0 & 0xffffff })
    #expect(throws: StitchError.limit) { try WebTileComposer(width: 1200, height: 16000) }
}

@Test(arguments: FrameDecoration.Style.allCases)
func frameDecorationKeepsOriginalSize(style: FrameDecoration.Style) throws {
    let original = CGSize(width: 1284, height: 5856)
    let thin = FrameDecoration(style: style, thickness: .thin).layout(for: original)
    let wide = FrameDecoration(style: style, thickness: .wide).layout(for: original)
    #expect(thin.content.size == original)
    #expect(wide.content.size == original)
    #expect(wide.size.width > thin.size.width && wide.size.height > thin.size.height)
    #expect(thin.content.minX == thin.inset)
    #expect(thin.content.minY == thin.inset + ceil(thin.screenRadius))
    #expect(thin.screen.contains(thin.content))
    #expect(wide.screen.contains(wide.content))
    let decoration = FrameDecoration(style: style)
    let layout = decoration.layout(for: CGSize(width: 100, height: 200))
    let ctx = try #require(CGContext(data: nil, width: Int(layout.size.width), height: Int(layout.size.height),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    decoration.draw(in: ctx, layout: layout)
    ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    ctx.fill(layout.content)
    let image = try #require(ctx.makeImage())
    let content = try #require(image.cropping(to: layout.content))
    #expect(content.width == 100 && content.height == 200)
}

@Test func webCaptureAndFramePersist() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let image = try Stitcher.image(Array(repeating: 0x00eeeeee, count: 80 * 200), width: 80)
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    var item = try await Recent.store(.webPage(data as Data), in: root)
    item.state.edits.decoration = FrameDecoration(style: .silverPhone, thickness: .wide)
    try item.write()
    let restored = try Recent.read(item.id)
    #expect(restored.state.edits.decoration == item.state.edits.decoration)
    let source = try await restored.restore()
    let (rendered, skipped) = try await source.render(Cleanup())
    #expect(rendered.width == 80 && rendered.height == 200 && skipped == 0)
}

@Test(arguments: [FrameDecoration.Screen.notch, .island])
func cutoutReservesHeaderWithoutBottomPadding(screen: FrameDecoration.Screen) throws {
    let original = CGSize(width: 1170, height: 8000)
    let decoration = FrameDecoration(style: .graphitePhone, screen: screen)
    let layout = decoration.layout(for: original)
    #expect(layout.content.size == original)
    #expect(layout.header.height > 0)
    #expect(layout.header.maxY == layout.content.minY)
    let plain = FrameDecoration(style: .graphitePhone).layout(for: original)
    #expect(plain.header.isEmpty)
    #expect(plain.content.size == original)
    #expect(layout.size.height == original.height + 2 * layout.inset + layout.header.height)
    #expect(layout.screen.maxY == layout.content.maxY)
    #expect(plain.screen.maxY == plain.content.maxY)
    #expect(FrameDecoration(style: .mint, screen: screen).layout(for: original).header.isEmpty)
}

@Test(arguments: Watermark.Position.allCases)
func watermarkStaysInsideLongImage(position: Watermark.Position) throws {
    var watermark = Watermark()
    watermark.position = position
    let content = CGRect(x: 45, y: 100, width: 1170, height: 9000)
    let rect = watermark.textRect(size: CGSize(width: 800, height: 50), in: content)
    #expect(watermark.availableRect(in: content).contains(rect))
    if position == .center { #expect(rect.midY == content.midY) }
    if position == .bottomRight { #expect(rect.maxY == watermark.availableRect(in: content).maxY) }
}

@Test func watermarkDefaultsToTealAndPreservesSavedInk() throws {
    #expect(Watermark().ink == .teal)
    for ink in Watermark.Ink.allCases {
        let saved = try PropertyListEncoder().encode(Watermark(ink: ink))
        #expect(try PropertyListDecoder().decode(Watermark.self, from: saved).ink == ink)
    }
}

@Test func customWatermarkSurvivesReopenAndCanReturnToPreset() throws {
    var mark = Watermark()
    mark.customColor = try #require(Watermark.RGB(CGColor(red: 1, green: 0.8, blue: 0, alpha: 1)))
    #expect(!mark.needsLightOutline)
    let saved = try PropertyListEncoder().encode(mark)
    var restored = try PropertyListDecoder().decode(Watermark.self, from: saved)
    #expect(restored == mark)
    restored.select(.teal)
    #expect(restored == Watermark())
    #expect(restored.needsLightOutline)
}

@Test func watermarkAndScreenRoundTrip() throws {
    var edits = Edits()
    edits.decoration = FrameDecoration(style: .silverPhone, thickness: .wide, screen: .island)
    edits.watermark = Watermark(text: "示例", ink: .mint, position: .center, size: 0.06, opacity: 0.4)
    let data = try PropertyListEncoder().encode(edits)
    #expect(try PropertyListDecoder().decode(Edits.self, from: data) == edits)
    let old = try PropertyListEncoder().encode(Edits())
    #expect(try PropertyListDecoder().decode(Edits.self, from: old).watermark == nil)
}

@Test(arguments: [FrameDecoration.Screen.notch, .island])
func phoneHeaderIncludesSeparateStatusBar(screen: FrameDecoration.Screen) throws {
    let decoration = FrameDecoration(style: .graphitePhone, screen: screen)
    for original in [CGSize(width: 1170, height: 6000), CGSize(width: 1170, height: 220)] {
        let layout = decoration.layout(for: original)
        let phone = try #require(decoration.phoneHeader(for: layout))
        #expect(layout.header.contains(phone.cutout))
        #expect(layout.header.contains(phone.time))
        #expect(layout.header.contains(phone.indicators))
        #expect(phone.time.maxX < phone.cutout.minX)
        #expect(phone.cutout.maxX < phone.indicators.minX)
        #expect(layout.content.size == original)
        if screen == .notch {
            #expect(phone.cutout.minY == layout.header.minY)
        } else {
            #expect(phone.cutout.minY > layout.header.minY)
        }
    }
}


@Test(arguments: FrameDecoration.Screen.allCases)
func phoneCornersScaleWithDisplayNotBezel(screen: FrameDecoration.Screen) throws {
    let original = CGSize(width: 390, height: 2000)
    let expectedRadius: CGFloat = screen == .notch ? 47.33 : 390 * 55 / 393
    for thickness in FrameDecoration.Thickness.allCases {
        let decoration = FrameDecoration(style: .graphitePhone, thickness: thickness, screen: screen)
        let layout = decoration.layout(for: original)
        #expect(abs(layout.screenRadius - expectedRadius) < 0.001)
        #expect(layout.content.size == original)
        #expect(layout.screen.contains(layout.content))
        let path = layout.screenPath
        #expect(layout.screen.maxY == layout.content.maxY)
        #expect(layout.size.height - layout.content.maxY == layout.inset)
        for x in [layout.content.minX + 0.5, layout.content.maxX - 0.5] {
            #expect(path.contains(CGPoint(x: x, y: layout.content.minY + 0.5)))
            #expect(!path.contains(CGPoint(x: x, y: layout.content.maxY - 0.5)))
        }
        #expect(!path.contains(CGPoint(x: layout.screen.minX + 1, y: layout.screen.minY + 1)))
        #expect(!path.contains(CGPoint(x: layout.screen.maxX - 1, y: layout.screen.maxY - 1)))
        #expect(path.contains(CGPoint(x: layout.screen.midX, y: layout.screen.minY + 1)))
        #expect(path.contains(CGPoint(x: layout.screen.midX, y: layout.screen.maxY - 1)))
        let doubled = decoration.layout(for: CGSize(width: original.width * 2, height: original.height * 2))
        #expect(abs(doubled.screenRadius - layout.screenRadius * 2) < 0.001)
    }
}

@Test(arguments: FrameDecoration.Screen.allCases)
func roundedPhoneFrameClipsOnlyBottomCorners(screen: FrameDecoration.Screen) throws {
    let decoration = FrameDecoration(style: .silverPhone, screen: screen)
    let width = 117, height = 250
    let pixels = (0..<(width * height)).map { i in
        let red = UInt32(i % 251) << 16
        let green = UInt32((i / width) % 251) << 8
        let blue = UInt32(i % width)
        return i / width == height - 1 ? 0xff0000 : red | green | blue
    }
    let source = try Stitcher.image(pixels, width: width)
    let layout = decoration.layout(for: CGSize(width: width, height: height))
    let ctx = try #require(CGContext(data: nil, width: Int(layout.size.width), height: Int(layout.size.height),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    // Apply the same screen clip as Editor.export(), then draw the original
    // CGImage unscaled using Core Graphics' bottom-left image coordinates.
    ctx.translateBy(x: 0, y: layout.size.height)
    ctx.scaleBy(x: 1, y: -1)
    decoration.draw(in: ctx, layout: layout)
    ctx.addPath(layout.screenPath)
    ctx.clip()
    ctx.scaleBy(x: 1, y: -1)
    ctx.translateBy(x: 0, y: -layout.size.height)
    ctx.interpolationQuality = .none
    ctx.draw(source, in: CGRect(x: layout.content.minX, y: layout.size.height - layout.content.maxY,
                                width: layout.content.width, height: layout.content.height))
    let result = try #require(ctx.makeImage())
    let crop = try #require(result.cropping(to: layout.content))
    let original = try Frame(source)
    let actual = try Frame(crop)
    #expect(actual.width == width && actual.height == height)
    // All rows above the rounded bottom and the middle of every row remain
    // pixel-identical. Only the corners outside the display are hidden.
    let safeRows = height - Int(ceil(layout.screenRadius))
    #expect(actual.pixels.prefix(safeRows * width).map { $0 & 0xffffff }
            == original.pixels.prefix(safeRows * width).map { $0 & 0xffffff })
    for row in 0..<height {
        let center = row * width + width / 2
        #expect(actual.pixels[center] & 0xffffff == original.pixels[center] & 0xffffff)
    }
    let bottomLeft = (height - 1) * width
    for corner in [bottomLeft, bottomLeft + width - 1] {
        #expect(actual.pixels[corner] & 0xffffff != original.pixels[corner] & 0xffffff)
    }
    #expect(layout.content.maxY == layout.screen.maxY)
    #expect(layout.size.height - layout.content.maxY == layout.inset)
}

@Test(arguments: FrameDecoration.Screen.allCases, [true, false])
func phoneHeaderFollowsCroppedTopWithoutBottomPadding(screen: FrameDecoration.Screen, dark: Bool) throws {
    let width = 390, height = 700, crop = 11
    let frame = FrameDecoration(style: .silverPhone, screen: screen)
    let layout = frame.layout(for: CGSize(width: width, height: height))
    let top: UInt32 = dark ? 0 : 0xffffff
    let bottom: UInt32 = dark ? 0xffffff : 0
    var rows = [UInt32](repeating: 0x888888, count: width * (height + 2 * crop))
    for x in 0..<width {
        rows[crop * width + x] = x < 40 ? bottom : top
        rows[(crop + height - 1) * width + x] = bottom
    }
    let source = try Stitcher.image(rows, width: width)
    let ctx = try #require(CGContext(data: nil, width: Int(layout.size.width), height: Int(layout.size.height),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.translateBy(x: 0, y: layout.size.height)
    ctx.scaleBy(x: 1, y: -1)
    frame.draw(in: ctx, layout: layout, source: source, cropTop: crop)
    let result = try Frame(#require(ctx.makeImage()))
    let x = Int(layout.content.midX)
    #expect(result.gray(x, Int(layout.content.minY) - 1) == (dark ? 0 : 255))
    #expect(layout.screen.maxY == layout.content.maxY)
    #expect(layout.size.height - layout.content.maxY == layout.inset)
    if let header = frame.phoneHeader(for: layout) {
        for area in [header.time, header.indicators] {
            let y = Int(area.midY)
            #expect((Int(area.minX)..<Int(area.maxX)).contains {
                dark ? result.gray($0, y) > 180 : result.gray($0, y) < 75
            })
        }
    }
}

@Test(arguments: [UInt32(0), UInt32(0xffffff)])
func plainStatusBarFitsWithoutExtraHeader(background: UInt32) throws {
    let size = CGSize(width: 390, height: 700)
    let phone = FrameDecoration(style: .silverPhone)
    var pixels = [UInt32](repeating: background, count: 390 * 710)
    // Details above the crop and inside the visible status bar are safe.
    let ink = background ^ 0xffffff
    pixels[1] = ink
    pixels[390 * 25 + 45] = ink
    let source = try Stitcher.image(pixels, width: 390)
    let flush = phone.layout(for: size, source: source, cropTop: 10)
    #expect(flush.content.minY == flush.screen.minY)
    #expect(flush.content.size == size)
    let island = FrameDecoration(style: .silverPhone, screen: .island)
    #expect(island.layout(for: size, source: source, cropTop: 10).header.height > 0)
    for x in [1, 388] {
        var detailed = pixels
        detailed[390 * 11 + x] = ink
        let image = try Stitcher.image(detailed, width: 390)
        let safe = phone.layout(for: size, source: image, cropTop: 10)
        #expect(safe.content.minY == safe.screen.minY + ceil(safe.screenRadius))
    }
}

@Test(arguments: FrameDecoration.Screen.allCases, [0, 1, 2, 3])
func phoneTopDoesNotExtendStrayWhiteOrTransparentRows(screen: FrameDecoration.Screen, sample: Int) throws {
    let width = 390, height = 700, crop = 8
    let frame = FrameDecoration(style: .silverPhone, screen: screen)
    func bitmap(_ w: Int, _ h: Int) throws -> CGContext {
        try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }
    let input = try bitmap(width, height + crop)
    let light = sample >= 2
    input.setFillColor(CGColor(gray: light ? 1 : 0, alpha: 1))
    input.fill(CGRect(x: 0, y: 0, width: width, height: height + crop))
    let strip = CGRect(x: 0, y: height - 2, width: width, height: 2)
    if sample == 0 {
        input.setFillColor(CGColor(gray: 1, alpha: 1))
        input.fill(strip)
    } else if sample != 2 {
        input.clear(strip)
    }
    let source = try #require(input.makeImage())
    let layout = frame.layout(for: CGSize(width: width, height: height), source: source, cropTop: crop)
    let output = try bitmap(Int(layout.size.width), Int(layout.size.height))
    output.translateBy(x: 0, y: layout.size.height)
    output.scaleBy(x: 1, y: -1)
    frame.draw(in: output, layout: layout, source: source, cropTop: crop)
    let result = try Frame(#require(output.makeImage()))
    #expect(result.gray(Int(layout.screen.minX + 80), Int(layout.screen.minY) + 1) == (light ? 255 : 0))
}

@Test(arguments: FrameDecoration.Screen.allCases, [false, true])
func recognizesCapturedStatusOnlyForSimulatedHeaders(screen: FrameDecoration.Screen, dark: Bool) throws {
    let frame = FrameDecoration(style: .silverPhone, screen: screen)
    let bg: UInt32 = dark ? 0 : 0xffffff
    var pixels = [UInt32](repeating: bg, count: 390 * 844)
    func block(_ columns: Range<Int>, _ rows: Range<Int>, _ ink: UInt32) {
        for y in rows {
            for x in columns { pixels[y * 390 + x] = ink }
        }
    }
    block(38..<98, 11..<31, 0xef3838)
    let single = try Stitcher.image(pixels, width: 390)
    #expect(frame.capturedStatusHeight(in: single) == 0)
    for columns in [280..<300, 306..<324, 331..<358] {
        block(columns, 15..<29, bg ^ 0xffffff)
    }
    let captured = try Stitcher.image(pixels, width: 390)
    let height = frame.capturedStatusHeight(in: captured)
    #expect(screen == .full ? height == 0 : (31...44).contains(height))
    block(160..<230, 12..<28, bg ^ 0xffffff)
    let title = try Stitcher.image(pixels, width: 390)
    #expect(frame.capturedStatusHeight(in: title) == 0)
}

@Test(arguments: [FrameDecoration.Screen.notch, .island], [false, true])
func wifiHasThreeDistinctBands(screen: FrameDecoration.Screen, dark: Bool) throws {
    let frame = FrameDecoration(style: .silverPhone, screen: screen)
    let width = 1170
    let layout = frame.layout(for: CGSize(width: width, height: 2400))
    let phone = try #require(frame.phoneHeader(for: layout))
    let source = try Stitcher.image([UInt32](repeating: dark ? 0 : 0xffffff, count: width * 100), width: width)
    let height = Int(layout.header.maxY)
    let ctx = try #require(CGContext(data: nil, width: Int(layout.size.width), height: height,
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    frame.draw(in: ctx, layout: layout, source: source)
    let output = try Frame(#require(ctx.makeImage()))
    let x = Int(phone.indicators.midX - phone.unit * 0.014)
    let rows = Int(phone.indicators.minY)..<Int(phone.indicators.maxY)
    var bands = [Int]()
    var gap = true
    for y in rows {
        let ink = dark ? output.gray(x, y) > 128 : output.gray(x, y) < 128
        if ink {
            if gap { bands.append(0) }
            bands[bands.count - 1] += 1
        }
        gap = !ink
    }
    #expect(bands.count == 3)
    #expect(bands.allSatisfy { $0 >= 6 })

    // At 3x, both inter-icon gaps should be at least five points.
    var gaps = [Int]()
    var previous: Int?
    for column in Int(phone.indicators.minX)..<Int(phone.indicators.maxX) {
        guard rows.contains(where: { dark ? output.gray(column, $0) > 128 : output.gray(column, $0) < 128 })
        else { continue }
        if let previous, column - previous > 8 { gaps.append(column - previous - 1) }
        previous = column
    }
    #expect(gaps.count == 2)
    #expect(gaps.allSatisfy { (15...19).contains($0) })
}
