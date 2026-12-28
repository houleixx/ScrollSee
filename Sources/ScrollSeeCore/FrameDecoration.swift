import CoreGraphics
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
    }

    func layout(for contentSize: CGSize) -> Layout {
        let base = min(contentSize.width, contentSize.height)
        let inset = max(2, (base * (style.isPhone ? 0.055 : 0.035) * thickness.factor).rounded())
        // Put the cutout above the screenshot so no original pixels are obscured.
        let headerHeight = screenStyle == .full ? 0 : max(2, (base * 0.09).rounded())
        return Layout(size: CGSize(width: contentSize.width + inset * 2,
                                   height: contentSize.height + inset * 2 + headerHeight),
                      content: CGRect(origin: CGPoint(x: inset, y: inset + headerHeight), size: contentSize),
                      inset: inset, header: CGRect(x: inset, y: inset, width: contentSize.width, height: headerHeight))
    }

    /// Original rectangular pixels are not clipped or scaled by the frame.
    func draw(in context: CGContext, layout: Layout) {
        let bounds = CGRect(origin: .zero, size: layout.size)
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(style.color)
        if style.isPhone {
            let edge = max(1, layout.inset * 0.12)
            let shell = bounds.insetBy(dx: edge, dy: edge)
            let radius = layout.inset * 1.9
            context.addPath(CGPath(roundedRect: shell, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
            let bezel = shell.insetBy(dx: edge * 2, dy: edge * 2)
            context.setFillColor(CGColor(gray: 0.055, alpha: 1))
            context.addPath(CGPath(roundedRect: bezel, cornerWidth: max(1, radius - edge * 2),
                                  cornerHeight: max(1, radius - edge * 2), transform: nil))
            context.fillPath()
            if !layout.header.isEmpty {
                let header = layout.header
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fill(header)
                context.setFillColor(CGColor(gray: 0.055, alpha: 1))
                let w = min(header.width * 0.55, header.height * (screenStyle == .notch ? 4.2 : 2.8))
                let h = header.height * (screenStyle == .notch ? 0.76 : 0.53)
                let y = screenStyle == .notch ? header.minY : header.midY - h / 2
                let shape = CGRect(x: header.midX - w / 2, y: y, width: w, height: h)
                if screenStyle == .notch {
                    // Flush to the top bezel, with rounded lower corners.
                    context.fill(CGRect(x: shape.minX, y: shape.minY, width: w, height: h / 2))
                }
                context.addPath(CGPath(roundedRect: shape, cornerWidth: h / 2, cornerHeight: h / 2, transform: nil))
                context.fillPath()
            }
            // Subtle physical side keys, outside the display area.
            context.setFillColor(style.color)
            let keyHeight = min(layout.size.height * 0.10, layout.inset * 4)
            let keyY = min(layout.size.height * 0.24, layout.inset * 7)
            for x in [CGFloat.zero, layout.size.width - edge * 2] {
                context.fill(CGRect(x: x, y: keyY, width: edge * 2, height: keyHeight))
            }
        } else {
            context.fill(bounds)
        }
    }
}
