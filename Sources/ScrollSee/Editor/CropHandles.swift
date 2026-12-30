import SwiftUI

struct CropHandles: View {
    // Allow for the ring and shadow inside the clipped preview.
    static let diameter: CGFloat = 40
    static let clearance: CGFloat = 8
    static let verticalInset = diameter / 2 + clearance

    let height: CGFloat
    @Binding var top: Double
    @Binding var bottom: Double
    @State private var dragStart: Double?

    var body: some View {
        ZStack {
            edge(upper: true, value: $top, limit: 0.98 - bottom)
            edge(upper: false, value: $bottom, limit: 0.98 - top)
        }.frame(height: height)
    }

    private func edge(upper: Bool, value: Binding<Double>, limit: Double) -> some View {
        let fraction = upper ? value.wrappedValue : 1 - value.wrappedValue
        return ZStack(alignment: upper ? .leading : .trailing) {
            Rectangle().fill(Color.lagoon).frame(height: 2)
                .shadow(color: .black.opacity(0.45), radius: 1)
            Image(systemName: "scissors").font(.system(size: 19, weight: .semibold))
                .rotationEffect(.degrees(upper ? 0 : 180)).foregroundStyle(Color.cropInk)
                .frame(width: Self.diameter, height: Self.diameter).background(
                    Color.cropFill, in: Circle()
                )
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                .padding(upper ? .leading : .trailing, Self.clearance)
        }
        .frame(height: 46)
        .contentShape(HandleArea(upper: upper, close: (1 - top - bottom) * height < 46))
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("cropArea"))
                .onChanged { drag in
                    if dragStart == nil { dragStart = value.wrappedValue }
                    let distance = (upper ? 1 : -1) * drag.translation.height / height
                    value.wrappedValue = min(limit, max(0, (dragStart ?? 0) + distance))
                }
                .onEnded { _ in dragStart = nil }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(upper ? tr("顶部剪刀") : tr("底部剪刀"))
        .accessibilityValue(value.wrappedValue.formatted(.percent.precision(.fractionLength(1))))
        .accessibilityAdjustableAction {
            value.wrappedValue = max(
                0, min(limit, value.wrappedValue + ($0 == .increment ? 0.001 : -0.001)))
        }
        .offset(y: (fraction - 0.5) * height)
    }
}

// Preserve both touch targets when the two cut lines are less than one handle apart.
private struct HandleArea: Shape {
    let upper: Bool
    let close: Bool

    func path(in rect: CGRect) -> Path {
        guard close else { return Path(rect) }
        let half = rect.divided(atDistance: rect.width / 2, from: .minXEdge)
        return Path(upper ? half.slice : half.remainder)
    }
}
