import SwiftUI

// Keep UI colors dynamic so switching appearance never recolors exported pixels.
extension UIColor {
    static func scrollSee(_ light: UIColor, dark rgb: UInt32, darkAlpha: CGFloat = 1) -> UIColor {
        let dark = UIColor(red: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: darkAlpha)
        return UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }

    // A+ dark surfaces and primary actions are shared with the share extension.
    static let pageRGB: UInt32 = 0x151E21
    static let actionRGB: UInt32 = 0x4DD9B5
    static let scrollDismiss = scrollSee(.label, dark: 0xFFFFFF, darkAlpha: 0.85)
    static let scrollPage = scrollSee(.systemBackground, dark: pageRGB)
    static let scrollMint = UIColor(red: 153 / 255, green: 235 / 255, blue: 208 / 255, alpha: 1)
    static let scrollInk = UIColor(red: 0, green: 56 / 255, blue: 51 / 255, alpha: 1)
    static let scrollButtonEdge = scrollSee(UIColor(red: 0, green: 0.40, blue: 0.34, alpha: 0.72),
                                            dark: 0, darkAlpha: 0)
}

extension Color {
    private static func themed(_ light: UIColor, dark: UInt32, darkAlpha: CGFloat = 1) -> Color {
        Color(uiColor: .scrollSee(light, dark: dark, darkAlpha: darkAlpha))
    }

    static let page = themed(UIColor(red: 0.95, green: 0.966, blue: 0.965, alpha: 1), dark: UIColor.pageRGB)
    static let screen = Color(uiColor: .scrollPage)
    static let panel = themed(.secondarySystemGroupedBackground, dark: 0x262E32)
    static let canvas = themed(.secondarySystemBackground, dark: UIColor.pageRGB)
    static let controlFill = themed(.systemBackground, dark: 0x354044)
    static let lagoon = themed(UIColor(red: 0, green: 0.45, blue: 0.41, alpha: 1), dark: 0x77E6C6)
    static let detailInk = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? .white.withAlphaComponent(0.78) : .secondaryLabel
    })
    static let iconFill = themed(UIColor(red: 0, green: 0.45, blue: 0.41, alpha: 1), dark: 0x48BEA4)
    static let iconInk = themed(.white, dark: 0x0A2B28)
    static let actionInk = themed(UIColor(red: 0, green: 0.32, blue: 0.29, alpha: 1), dark: UIColor.actionRGB)
    static let dismissInk = Color(uiColor: .scrollDismiss)
    static let flatAction = themed(UIColor(red: 0, green: 0.45, blue: 0.41, alpha: 1), dark: UIColor.actionRGB)
    static let toolInk = themed(.label, dark: 0xC3DBD6)
    static let chevronInk = themed(UIColor(red: 0, green: 0.32, blue: 0.29, alpha: 1), dark: 0xA1A1AA)
    static let draftInk = themed(UIColor(red: 0.55, green: 0.31, blue: 0, alpha: 1), dark: 0xFFC46B)
    static let savedInk = themed(UIColor(white: 0.38, alpha: 1), dark: 0xB2B8BC)
    static let actionFill = themed(UIColor(red: 0, green: 0.45, blue: 0.41, alpha: 0.12), dark: 0x223537)
    static let actionEdge = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? .white.withAlphaComponent(0.09)
            : UIColor(red: 0, green: 0.32, blue: 0.29, alpha: 0.28)
    })
    static let cardEdge = themed(UIColor(red: 0, green: 0.32, blue: 0.29, alpha: 0.26), dark: 0x384245, darkAlpha: 0.8)

    static let primaryFill = Color(uiColor: .scrollMint)
    static let primaryInk = Color(uiColor: .scrollInk)
    static let saveFill = themed(UIColor(red: 0, green: 0.45, blue: 0.41, alpha: 1), dark: 0x087F70)
    static let captureMint = themed(UIColor(red: 0.63, green: 1, blue: 0.87, alpha: 1), dark: 0xACF6DD)
    static let cropFill = themed(UIColor(red: 0, green: 0.45, blue: 0.41, alpha: 1), dark: 0xACF6DD)
    static let cropInk = themed(.white, dark: 0x003833)
    static let buttonEdge = Color(uiColor: .scrollButtonEdge)
    static let captureGradient = [
        themed(UIColor(red: 0.015, green: 0.21, blue: 0.25, alpha: 1), dark: 0x0A505A),
        themed(UIColor(red: 0.015, green: 0.40, blue: 0.40, alpha: 1), dark: 0x087772),
        themed(UIColor(red: 0.03, green: 0.68, blue: 0.57, alpha: 1), dark: 0x14B799)
    ]
}
