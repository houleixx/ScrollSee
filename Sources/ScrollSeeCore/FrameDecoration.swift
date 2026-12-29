import CoreGraphics
import CoreText
import Foundation

struct FrameDecoration: Codable, Equatable, Sendable {
    enum Style: String, CaseIterable, Codable, Sendable {
        case white, black, mint, graphitePhone, silverPhone

        var title: String {
            switch self {
            case .white: "白色"
            case .black: "黑色"
            case .mint: "薄荷绿"
            case .graphitePhone: "深灰"
            case .silverPhone: "银色"
            }
        }
        var isPhone: Bool { self == .graphitePhone || self == .silverPhone }
        var color: CGColor {
            switch self {
            case .white: CGColor(gray: 1, alpha: 1)
            case .black: CGColor(gray: 0.07, alpha: 1)
            case .mint: CGColor(red: 0.76, green: 0.94, blue: 0.88, alpha: 1)
            case .graphitePhone: CGColor(red: 0.19, green: 0.21, blue: 0.23, alpha: 1)
            case .silverPhone: CGColor(red: 0.72, green: 0.74, blue: 0.77, alpha: 1)
            }
        }
    }

    enum Thickness: String, CaseIterable, Codable, Sendable {
        case thin, regular, wide
        var title: String {
            switch self {
            case .thin: "窄"
            case .regular: "标准"
            case .wide: "宽"
            }
        }
        var factor: CGFloat {
            switch self {
            case .thin: 0.7
            case .regular: 1
            case .wide: 1.45
            }
        }
    }

    enum Screen: String, CaseIterable, Codable, Sendable {
        case full, notch, island

        var title: String {
            switch self {
            case .full: "无开孔"
            case .notch: "刘海屏"
            case .island: "灵动岛"
            }
        }
    }

    var style: Style
    var thickness: Thickness = .regular
    // Optional keeps existing saved projects compatible.
    var screen: Screen?

    var screenStyle: Screen { style.isPhone ? (screen ?? .full) : .full }

    // Match an iPhone clock/recording capsule and the right-hand status
    // cluster on the same baseline. Never trim a fixed height from a page.
    func capturedStatusHeight(in image: CGImage) -> Int {
        guard screenStyle != .full, image.width >= 200, image.height > image.width,
              let strip = image.cropping(to: CGRect(x: 0, y: 0, width: image.width,
                                                    height: image.width * 54 / 390)),
              let sample = try? Frame(strip, targetWidth: 390, targetHeight: 54) else { return 0 }
        var left = Set<Int>(), right = Set<Int>()
        var first = 54, last = 0
        for y in 3..<49 {
            let base = sample.gray(195, y)
            func ink(_ x: Int) -> Bool { abs(sample.gray(x, y) - base) > 36 }
            // Leave navigation bars and central titles intact.
            if (118..<272).filter(ink).count > 5 { return 0 }
            let clock = (22..<115).filter(ink)
            let icons = (275..<374).filter(ink)
            if clock.count >= 4 && icons.count >= 5 {
                first = min(first, y)
                last = y
                left.formUnion(clock)
                right.formUnion(icons)
            }
        }
        guard (8...23).contains(first), (8...23).contains(last - first),
              (25...78).contains(left.count), (38...89).contains(right.count),
              right.contains(where: { $0 > 347 }), right.contains(where: { $0 < 312 }),
              left.contains(where: { $0 < 65 }) else { return 0 }
        return (min(52, last + 6) * image.width + 389) / 390
    }

    struct Layout {
        let size: CGSize
        let content: CGRect
        let inset: CGFloat
        let header: CGRect
        let screen: CGRect
        let screenRadius: CGFloat

        var screenPath: CGPath {
            FrameDecoration.continuousOutline(in: screen, radius: screenRadius)
        }
    }

    func layout(for contentSize: CGSize, source: CGImage? = nil, cropTop: Int = 0) -> Layout {
        let base = min(contentSize.width, contentSize.height)
        let inset = max(2, (base * (style.isPhone ? 0.032 : 0.035) * thickness.factor).rounded())
        // Reference the proportions of a 6.1-inch iPhone 14 (notch) and
        // iPhone 15 (island). The radius is independent of bezel thickness.
        let radius = style.isPhone ? base * (screenStyle == .notch ? 47.33 / 390 : 55.0 / 393) : 0
        let headerHeight: CGFloat
        switch screenStyle {
        case .full: headerHeight = 0
        case .notch: headerHeight = max(2, (base * 0.135).rounded(), ceil(radius))
        case .island: headerHeight = max(2, (base * 0.155).rounded(), ceil(radius))
        }
        // Reuse a uniform status-bar background. Keep the full inset for
        // detailed corners, unknown images and simulated cutouts.
        let flush = style.isPhone && screenStyle == .full && source.map {
            CGFloat($0.width) == contentSize.width &&
                Self.hasPlainCorners($0, cropTop: cropTop, radius: radius)
        } == true
        let top = flush ? 0 : max(headerHeight, ceil(radius))
        let bottom = ceil(radius)
        let screen = CGRect(x: inset, y: inset, width: contentSize.width,
                            height: top + contentSize.height + bottom)
        return Layout(size: CGSize(width: screen.maxX + inset, height: screen.maxY + inset),
                      content: CGRect(x: inset, y: inset + top,
                                      width: contentSize.width, height: contentSize.height),
                      inset: inset, header: CGRect(x: inset, y: inset, width: contentSize.width, height: headerHeight),
                      screen: screen, screenRadius: radius)
    }

    private static func hasPlainCorners(_ image: CGImage, cropTop: Int, radius: CGFloat) -> Bool {
        let side = Int(ceil(radius))
        guard side > 0, side <= 1024, cropTop >= 0, cropTop + side <= image.height,
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                        CGBitmapInfo.byteOrder32Big.rawValue),
              let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        context.setBlendMode(.copy)
        for x in [0, image.width - side] {
            guard let corner = image.cropping(to: bounds.offsetBy(dx: CGFloat(x), dy: CGFloat(cropTop))) else {
                return false
            }
            context.draw(corner, in: bounds)
            // Check only the area the rounded mask would cover, leaving
            // status text and indicators inside the display untouched.
            for y in 0..<side {
                let v = max(0, 1 - CGFloat(y) / radius)
                let span = Int(ceil(radius * (1 - pow(1 - pow(v, 2.25), 1 / 2.25))))
                let start = x == 0 ? 0 : side - span
                let reference = x == 0 ? 0 : (side - 1) * 4
                for column in start..<(start + span) {
                    let offset = (y * side + column) * 4
                    for channel in 0..<4 where abs(Int(bytes[offset + channel]) - Int(bytes[reference + channel])) > 8 {
                        return false
                    }
                }
            }
        }
        return true
    }

    // Continuous, gently squared corner profile rather than a circular
    // rounded rectangle. Use the same normalized curve for all three layers.
    static func continuousOutline(in rect: CGRect, radius: CGFloat) -> CGPath {
        let r = min(max(0, radius), rect.width / 2, rect.height / 2)
        guard r > 0 else { return CGPath(rect: rect, transform: nil) }
        let path = CGMutablePath()
        let steps = 40
        for corner in 0..<4 {
            for step in 0...steps {
                let t = Double(step) / Double(steps) * .pi / 2
                let a = r * CGFloat(1 - pow(max(0, cos(t)), 2 / 2.25))
                let b = r * CGFloat(1 - pow(max(0, sin(t)), 2 / 2.25))
                let point: CGPoint
                switch corner {
                case 0: point = CGPoint(x: rect.maxX - b, y: rect.minY + a)
                case 1: point = CGPoint(x: rect.maxX - a, y: rect.maxY - b)
                case 2: point = CGPoint(x: rect.minX + b, y: rect.maxY - a)
                default: point = CGPoint(x: rect.minX + a, y: rect.minY + b)
                }
                if corner == 0 && step == 0 { path.move(to: point) }
                else { path.addLine(to: point) }
            }
        }
        path.closeSubpath()
        return path
    }

    struct PhoneHeader {
        let cutout: CGRect
        let time: CGRect
        let indicators: CGRect
        let unit: CGFloat
    }

    /// Layout in the same top-left coordinate space used by image export.
    func phoneHeader(for layout: Layout) -> PhoneHeader? {
        let header = layout.header
        guard !header.isEmpty, screenStyle != .full else { return nil }
        let unit = min(layout.content.width, layout.content.height)
        let notch = screenStyle == .notch
        let width = unit * (notch ? 0.415 : 0.32)
        let height = unit * (notch ? 0.086 : 0.085)
        let y = header.minY + (notch ? 0 : unit * 0.029)
        let cutout = CGRect(x: header.midX - width / 2, y: y, width: width, height: height)
        let padding = unit * 0.07
        let gap = unit * 0.025
        let statusY = header.minY + header.height * 0.47
        let statusH = unit * 0.048
        let left = CGRect(x: header.minX + padding, y: statusY - statusH / 2,
                          width: max(0, cutout.minX - gap - header.minX - padding), height: statusH)
        let right = CGRect(x: cutout.maxX + gap, y: statusY - statusH / 2,
                           width: max(0, header.maxX - padding - cutout.maxX - gap), height: statusH)
        return PhoneHeader(cutout: cutout, time: left, indicators: right, unit: unit)
    }

    // A thin white separator or transparent margin should not become
    // an entire white header. Probe only inside the visible crop.
    private static func topColor(_ source: CGImage?, row: Int, height: Int) -> CGColor {
        let first = edgeColor(source, row: row)
        guard let source, height > 1 else { return first ?? bezelColor }
        let step = max(1, source.width / 100)
        let inner = [1, 2, 3].compactMap { offset -> CGColor? in
            let distance = min(height - 1, step * offset)
            return edgeColor(source, row: row + distance)
        }
        guard let first else { return inner.first ?? bezelColor }
        if let rgb = first.components, rgb.prefix(3).allSatisfy({ $0 > 0.90 }),
           inner.count == 3, inner.allSatisfy({ isDark($0) }) {
            return inner[0]
        }
        return first
    }

    private static var bezelColor: CGColor { CGColor(red: 0.055, green: 0.055, blue: 0.055, alpha: 1) }

    private static func isDark(_ color: CGColor) -> Bool {
        guard let rgb = color.components, rgb.count >= 3 else { return false }
        return 0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2] < 0.5
    }

    private static func edgeColor(_ source: CGImage?, row: Int) -> CGColor? {
        let count = 41
        guard let source, row >= 0, row < source.height,
              let strip = source.cropping(to: CGRect(x: 0, y: row, width: source.width, height: 1)),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let sample = CGContext(data: nil, width: count, height: 1, bitsPerComponent: 8,
                                     bytesPerRow: count * 4, space: space,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                         CGBitmapInfo.byteOrder32Big.rawValue),
              let bytes = sample.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: count, height: 1)
        sample.setBlendMode(.copy)
        sample.interpolationQuality = .none
        sample.draw(strip, in: rect)
        let opaque = (0..<count).filter { bytes[$0 * 4 + 3] >= 250 }
        guard opaque.count > count / 2 else { return nil }
        func median(_ channel: Int) -> CGFloat {
            let values = opaque.map { bytes[$0 * 4 + channel] }.sorted()
            return CGFloat(values[values.count / 2]) / 255
        }
        return CGColor(red: median(0), green: median(1), blue: median(2), alpha: 1)
    }

    /// Original rectangular pixels are not clipped or scaled by the frame.
    func draw(in context: CGContext, layout: Layout, source: CGImage? = nil, cropTop: Int = 0) {
        let bounds = CGRect(origin: .zero, size: layout.size)
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(style.color)
        if style.isPhone {
            let edge = min(layout.inset / 2, max(1, layout.inset * 0.18))
            let radius = layout.screenRadius + layout.inset
            context.addPath(Self.continuousOutline(in: bounds, radius: radius))
            context.fillPath()
            let bezel = bounds.insetBy(dx: edge, dy: edge)
            context.setFillColor(Self.bezelColor)
            context.addPath(Self.continuousOutline(in: bezel, radius: radius - edge))
            context.fillPath()
            let top = Self.topColor(source, row: cropTop, height: Int(layout.content.height))
            let bottom = Self.edgeColor(source, row: cropTop + Int(layout.content.height) - 1) ?? Self.bezelColor
            context.addPath(layout.screenPath)
            context.clip()
            context.setFillColor(top)
            context.fill(layout.screen)
            context.setFillColor(bottom)
            context.fill(CGRect(x: layout.screen.minX, y: layout.content.maxY,
                                width: layout.screen.width, height: layout.screen.maxY - layout.content.maxY))
            if let phone = phoneHeader(for: layout) {
                let dark = Self.isDark(top)
                drawPhoneHeader(in: context, phone: phone, ink: CGColor(gray: dark ? 1 : 0.055, alpha: 1))
            }
        } else {
            context.fill(bounds)
        }
    }

    private func drawPhoneHeader(in context: CGContext, phone: PhoneHeader, ink: CGColor) {
        let black = CGColor(gray: 0.055, alpha: 1)
        context.saveGState()
        defer { context.restoreGState() }

        // The notch meets the bezel with curved shoulders; the island is a pill.
        context.setFillColor(black)
        let cutout = phone.cutout
        if screenStyle == .notch {
            let path = CGMutablePath()
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: cutout.minX + cutout.width * x / 180,
                        y: cutout.minY + cutout.height * y / 34)
            }
            path.move(to: point(0, 0))
            path.addLine(to: point(180, 0))
            path.addCurve(to: point(166, 15), control1: point(168, 0), control2: point(166, 6))
            path.addCurve(to: point(145, 34), control1: point(166, 26), control2: point(160, 34))
            path.addLine(to: point(35, 34))
            path.addCurve(to: point(14, 15), control1: point(20, 34), control2: point(14, 26))
            path.addCurve(to: point(0, 0), control1: point(14, 6), control2: point(12, 0))
            path.closeSubpath()
            context.addPath(path)
        } else {
            context.addPath(CGPath(roundedRect: cutout, cornerWidth: cutout.height / 2,
                                   cornerHeight: cutout.height / 2, transform: nil))
        }
        context.fillPath()
        // Muted glass detail on the black camera area; these are decorative,
        // not live sensors or camera images.
        let lensDiameter = phone.unit * 0.016
        let lensX = cutout.maxX - cutout.height * (screenStyle == .notch ? 0.85 : 0.48)
        context.setFillColor(CGColor(red: 0.075, green: 0.11, blue: 0.17, alpha: 1))
        context.fillEllipse(in: CGRect(x: lensX - lensDiameter / 2, y: cutout.midY - lensDiameter / 2,
                                       width: lensDiameter, height: lensDiameter))
        if screenStyle == .notch {
            let speaker = CGRect(x: cutout.midX - phone.unit * 0.043, y: cutout.midY - phone.unit * 0.004,
                                 width: phone.unit * 0.086, height: phone.unit * 0.008)
            context.setFillColor(CGColor(gray: 0.16, alpha: 1))
            context.addPath(CGPath(roundedRect: speaker, cornerWidth: speaker.height / 2,
                                   cornerHeight: speaker.height / 2, transform: nil))
            context.fillPath()
        }

        // A static status bar is part of the device frame, independent of the capture.
        // Draw CoreText in the top-left image coordinate space (UIKit is flipped).
        let font = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, phone.unit * 0.044, nil)
        let text = NSAttributedString(string: "9:41", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink
        ])
        let line = CTLineCreateWithAttributedString(text as CFAttributedString)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: phone.time.midX - width / 2,
                                       y: phone.time.midY + (ascent - descent) / 2)
        CTLineDraw(line, context)
        context.restoreGState()
        drawStatusIndicators(in: context, area: phone.indicators, unit: phone.unit, color: ink)
    }

    private func drawStatusIndicators(in context: CGContext, area: CGRect, unit: CGFloat, color: CGColor) {
        // Measure the gaps from the visible edges, including the battery stroke.
        let gap: CGFloat = 0.45
        let wifiCenter = 1.16 + gap + 0.70
        let batteryLeft = wifiCenter + 0.70 + gap + 0.04
        let groupWidth = batteryLeft + 1.73 + 0.17
        let size = min(unit * 0.033, area.width / groupWidth)
        guard size > 0 else { return }
        let y = area.midY
        let start = area.midX - size * groupWidth / 2
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(color)
        for index in 0..<4 {
            let height = size * (0.40 + CGFloat(index) * 0.20)
            let rect = CGRect(x: start + CGFloat(index) * size * 0.31,
                              y: y + size / 2 - height, width: size * 0.23, height: height)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: size * 0.06,
                                   cornerHeight: size * 0.06, transform: nil))
            context.fillPath()
        }
        // Two concentric bands and a solid fan share the same apex.
        // Round only the corners so the gaps remain open at preview scale.
        context.setStrokeColor(color)
        context.saveGState()
        context.translateBy(x: start + size * wifiCenter, y: y + size * 0.48)
        context.scaleBy(x: size, y: size)
        context.setLineJoin(.round)
        context.setLineWidth(0.045)
        for (outer, inner): (CGFloat, CGFloat) in [(0.96, 0.78), (0.575, 0.425), (0.23, 0)] {
            context.addArc(center: .zero, radius: outer, startAngle: -.pi * 0.75,
                           endAngle: -.pi * 0.25, clockwise: false)
            if inner > 0 {
                context.addArc(center: .zero, radius: inner, startAngle: -.pi * 0.25,
                               endAngle: -.pi * 0.75, clockwise: true)
            } else {
                context.addLine(to: .zero)
            }
            context.closePath()
            context.drawPath(using: .fillStroke)
        }
        context.restoreGState()
        // Battery outline, charge fill and terminal.
        let battery = CGRect(x: start + size * batteryLeft, y: y - size * 0.49,
                             width: size * 1.73, height: size * 0.98)
        context.setLineWidth(size * 0.08)
        context.addPath(CGPath(roundedRect: battery, cornerWidth: size * 0.22,
                               cornerHeight: size * 0.22, transform: nil))
        context.strokePath()
        let fill = battery.insetBy(dx: size * 0.14, dy: size * 0.14)
        context.addPath(CGPath(roundedRect: fill, cornerWidth: size * 0.10,
                               cornerHeight: size * 0.10, transform: nil))
        context.fillPath()
        context.fill(CGRect(x: battery.maxX + size * 0.07, y: y - size * 0.17,
                            width: size * 0.10, height: size * 0.34))
    }
}
