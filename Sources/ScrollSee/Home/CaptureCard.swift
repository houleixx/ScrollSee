import SwiftUI

struct CaptureCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    let recording: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if recording {
                Label("录制已开始", systemImage: "record.circle.fill")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.white.opacity(0.16), in: Capsule())
                Text("请切换到要截图的 App")
                    .font(.title2.bold())
                Label("从屏幕底部上滑并停顿，选择目标 App，再慢慢向上滑动。", systemImage: "rectangle.on.rectangle")
                    .font(.body).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("滚动截图").font(.title.bold())
                    Text("点「开始直播」后，切换到要截图的 App，缓慢向上滑动。")
                        .font(.subheadline).lineSpacing(3).foregroundStyle(.white.opacity(0.95))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.trailing, typeSize <= .large ? 100 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .trailing) {
                    if typeSize <= .large {
                        PaperIllustration()
                            .frame(width: 150, height: 190)
                            .scaleEffect(0.68)
                            .frame(width: 94, height: 86)
                            .allowsHitTesting(false)
                    }
                }
                startButton
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.015, green: 0.21, blue: 0.25),
                    Color(red: 0.015, green: 0.40, blue: 0.40), Color(red: 0.03, green: 0.68, blue: 0.57),
                ],
                startPoint: .bottomLeading, endPoint: .topTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    // Keep ReplayKit as the touch target across the whole visible button.
    private var startButton: some View {
        Label("开始滚动截图", systemImage: "record.circle")
            .font(.headline.bold())
            .foregroundStyle(Color(red: 0, green: 0.22, blue: 0.20))
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color(red: 0.63, green: 1, blue: 0.87))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .background { CapturePicker() }
            .contentShape(Capsule())
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.13), radius: 6, y: 3)
    }

}

private struct PaperIllustration: View {
    var body: some View {
        ZStack {
            ForEach(0..<4) { index in
                Circle().stroke(.white.opacity(0.14), lineWidth: 1)
                    .frame(width: CGFloat(170 + index * 39))
            }
            VStack(alignment: .leading, spacing: 8) {
                Capsule().frame(width: 45, height: 6)
                landscape
                ForEach([75, 60, 70, 38], id: \.self) { length in
                    Capsule().frame(width: CGFloat(length), height: 4).opacity(0.3)
                }
            }
            .foregroundStyle(Color(red: 0.0, green: 0.32, blue: 0.36))
            .padding(11).background(.white, in: RoundedRectangle(cornerRadius: 13))
            .shadow(color: .black.opacity(0.22), radius: 10, y: 10)
            .rotationEffect(.degrees(11))
            ForEach(0..<4) { i in
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 19))
                    p.addQuadCurve(to: CGPoint(x: 19, y: 0), control: CGPoint(x: 0, y: 0))
                    p.addLine(to: CGPoint(x: 24, y: 0))
                }
                .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(width: 128, height: 128).rotationEffect(.degrees(Double(i) * 90))
            }
            Capsule().fill(.mint).frame(width: 142, height: 3)
                .shadow(color: .mint, radius: 5).offset(y: 14)
        }.accessibilityHidden(true)
    }

    private var landscape: some View {
        ZStack {
            Color(red: 0.66, green: 0.94, blue: 0.91)
            Circle().fill(Color(red: 1, green: 0.78, blue: 0.39)).frame(width: 20).offset(x: 17, y: -10)
            Path { p in
                p.move(to: CGPoint(x: 0, y: 37))
                p.addLine(to: CGPoint(x: 28, y: 14))
                p.addLine(to: CGPoint(x: 76, y: 55))
                p.addLine(to: CGPoint(x: 0, y: 55))
            }.fill(Color(red: 0.09, green: 0.67, blue: 0.58))
            Path { p in
                p.move(to: CGPoint(x: 0, y: 56))
                p.addLine(to: CGPoint(x: 75, y: 22))
                p.addLine(to: CGPoint(x: 75, y: 56))
            }.fill(Color(red: 0.0, green: 0.34, blue: 0.39))
        }.frame(width: 75, height: 55).clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
