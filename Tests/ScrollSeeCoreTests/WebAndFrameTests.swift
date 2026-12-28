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
    #expect(thin.content.minX == thin.inset && thin.content.minY == thin.inset)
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
func cutoutReservesHeaderWithoutCropping(screen: FrameDecoration.Screen) throws {
    let original = CGSize(width: 1170, height: 8000)
    let decoration = FrameDecoration(style: .graphitePhone, screen: screen)
    let layout = decoration.layout(for: original)
    #expect(layout.content.size == original)
    #expect(layout.header.height > 0)
    #expect(layout.header.maxY == layout.content.minY)
    let plain = FrameDecoration(style: .graphitePhone).layout(for: original)
    #expect(layout.size.height == plain.size.height + layout.header.height)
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
