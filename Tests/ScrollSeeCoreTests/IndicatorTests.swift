import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import ScrollSeeCore

private func indicatorSample(width: Int, dark: Bool, jpeg: Bool, bar: Bool) throws -> Frame {
    let height = width * 2
    let scale = CGFloat(width) / 428
    let ctx = try #require(
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let colors = [
        CGColor(red: 0.10, green: 0.16, blue: 0.26, alpha: 1),
        CGColor(red: 0.38, green: 0.31, blue: 0.28, alpha: 1),
    ]
    let gradient = try #require(
        CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors as CFArray, locations: nil))
    ctx.drawLinearGradient(
        gradient, start: .zero, end: CGPoint(x: width / 3, y: width / 8),
        options: .drawsAfterEndLocation)
    if !dark {
        ctx.setFillColor(gray: 0.98, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    if bar {
        ctx.scaleBy(x: scale, y: scale)
        for (padding, opacity) in [(2.0, 0.08), (1.0, 0.15), (0.0, 0.68)] {
            let rect = CGRect(x: 140, y: 8, width: 148, height: 5).insetBy(dx: -padding, dy: -padding)
            ctx.setFillColor(gray: dark ? 1 : 0, alpha: opacity)
            ctx.addPath(
                CGPath(
                    roundedRect: rect, cornerWidth: rect.height / 2,
                    cornerHeight: rect.height / 2, transform: nil))
            ctx.fillPath()
        }
    }
    let image = try #require(ctx.makeImage())
    guard jpeg else { return try Frame(image) }
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
    try #require(CGImageDestinationFinalize(destination))
    let source = try #require(CGImageSourceCreateWithData(data, nil))
    return try Frame(try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)))
}

@Test(arguments: [390, 428, 900, 1284], [true, false])
func removesIndicatorHalo(width: Int, dark: Bool) throws {
    let clean = try indicatorSample(width: width, dark: dark, jpeg: false, bar: false)
    for jpeg in [false, true] {
        var frame = try indicatorSample(width: width, dark: dark, jpeg: jpeg, bar: true)
        let original = frame.pixels
        frame.removeHomeIndicator()
        var worst = 0
        for row in (frame.height - width * 16 / 428)..<(frame.height - width * 5 / 428) {
            for x in (width * 136 / 428)..<(width * 292 / 428) {
                worst = max(worst, abs(frame.gray(x, row) - clean.gray(x, row)))
            }
        }
        #expect(worst <= (jpeg ? 10 : 2), "JPEG: \(jpeg)")
        let protected = (frame.height - width / 20) * width
        #expect(original.prefix(protected).elementsEqual(frame.pixels.prefix(protected)))
    }
}

@Test func protectsDetailNearIndicator() throws {
    var frame = try indicatorSample(width: 428, dark: false, jpeg: false, bar: true)
    // A fine stroke near the bar must not be painted over by the wider repair margin.
    let row = frame.height - 17
    for x in 168...176 { frame.pixels[row * frame.width + x] = 0 }
    frame.removeHomeIndicator()
    #expect(frame.gray(172, row) == 0)
    #expect(frame.gray(214, frame.height - 10) >= 245)
}
