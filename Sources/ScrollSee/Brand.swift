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

extension Color {
    static let actionInk = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.55, green: 1, blue: 0.89, alpha: 1)
            : UIColor(red: 0, green: 0.32, blue: 0.29, alpha: 1)
    })
    static let onLagoon = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? .black : .white
    })
}

extension View {
    func actionSurface<S: InsettableShape>(_ shape: S, selected: Bool = false) -> some View {
        foregroundStyle(selected ? Color.onLagoon : .actionInk)
            .background(selected ? Color.lagoon : Color.lagoon.opacity(0.12), in: shape)
            .overlay(shape.strokeBorder(Color.actionInk.opacity(selected ? 1 : 0.64)))
            .contentShape(shape)
    }
}

struct ActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var pill = false

    func makeBody(configuration: Configuration) -> some View {
        Group {
            if pill {
                configuration.label.font(.subheadline.bold())
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .actionSurface(Capsule())
            } else {
                configuration.label
            }
        }
        .brightness(configuration.isPressed ? -0.14 : 0)
        .opacity(enabled ? 1 : 0.42)
    }
}
