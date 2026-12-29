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
            case .graphitePhone: "深色外壳"
            case .silverPhone: "银色外壳"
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

    func layout(for contentSize: CGSize) -> Layout {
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
        // Reserve rounded display corners outside the original rectangle.
        // In all phone styles the screenshot itself is never clipped or scaled.
        let top = max(headerHeight, ceil(radius))
        let bottom = ceil(radius)
        let screen = CGRect(x: inset, y: inset, width: contentSize.width,
                            height: top + contentSize.height + bottom)
        return Layout(size: CGSize(width: screen.maxX + inset, height: screen.maxY + inset),
                      content: CGRect(x: inset, y: inset + top,
                                      width: contentSize.width, height: contentSize.height),
                      inset: inset, header: CGRect(x: inset, y: inset, width: contentSize.width, height: headerHeight),
                      screen: screen, screenRadius: radius)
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

    /// Original rectangular pixels are not clipped or scaled by the frame.
    func draw(in context: CGContext, layout: Layout) {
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
            context.setFillColor(CGColor(gray: 0.055, alpha: 1))
            context.addPath(Self.continuousOutline(in: bezel, radius: radius - edge))
            context.fillPath()
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.addPath(layout.screenPath)
            context.fillPath()
            if let phone = phoneHeader(for: layout) {
                drawPhoneHeader(in: context, layout: layout, phone: phone)
            }
        } else {
            context.fill(bounds)
        }
    }

    private func drawPhoneHeader(in context: CGContext, layout: Layout, phone: PhoneHeader) {
        let black = CGColor(gray: 0.055, alpha: 1)
        context.saveGState()
        defer { context.restoreGState() }
        context.addPath(layout.screenPath)
        context.clip()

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
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): black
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
        drawStatusIndicators(in: context, area: phone.indicators, unit: phone.unit, color: black)
    }

    private func drawStatusIndicators(in context: CGContext, area: CGRect, unit: CGFloat, color: CGColor) {
        let size = min(unit * 0.033, area.width / 5.1)
        guard size > 0 else { return }
        let y = area.midY
        let start = area.midX - size * 2.55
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
        // Wi-Fi arcs and point.
        let wifiX = start + size * 2.10
        context.setStrokeColor(color)
        context.setLineCap(.round)
        context.setLineWidth(size * 0.14)
        for level in 0..<3 {
            let half = size * (0.56 - CGFloat(level) * 0.16)
            let row = y - size * (0.24 - CGFloat(level) * 0.27)
            context.move(to: CGPoint(x: wifiX - half, y: row))
            context.addQuadCurve(to: CGPoint(x: wifiX + half, y: row),
                                 control: CGPoint(x: wifiX, y: row - half * 0.73))
            context.strokePath()
        }
        context.fillEllipse(in: CGRect(x: wifiX - size * 0.09, y: y + size * 0.40,
                                       width: size * 0.18, height: size * 0.18))
        // Battery outline, charge fill and terminal.
        let battery = CGRect(x: start + size * 3.13, y: y - size * 0.49,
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
