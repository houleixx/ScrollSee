import SwiftUI

extension Color {
    static let lagoon = Color(
        uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.20, green: 0.85, blue: 0.72, alpha: 1)
                : UIColor(red: 0.0, green: 0.45, blue: 0.41, alpha: 1)
        })
    static let page = Color(
        uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.045, green: 0.075, blue: 0.085, alpha: 1)
                : UIColor(red: 0.95, green: 0.966, blue: 0.965, alpha: 1)
        })
}
