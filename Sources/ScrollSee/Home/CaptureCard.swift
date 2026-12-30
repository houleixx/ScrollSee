import SwiftUI

struct CaptureCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    let recording: Bool

    private func instruction(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: "\(number).circle.fill")
                .foregroundStyle(Color.captureMint)
                .accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if recording {
                Label(tr("录制已开始"), systemImage: "record.circle.fill")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.white.opacity(0.16), in: Capsule())
                Text(tr("请切换到要截图的 App"))
                    .font(.title2.bold())
                Label(tr("从屏幕底部上滑并停顿，选择目标 App，再慢慢向上滑动。"), systemImage: "rectangle.on.rectangle")
                    .font(.body).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(tr("截完后，点顶部红色标记结束直播。"))
                    .font(.subheadline.weight(.medium))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("滚动截图")).font(.title.bold())
                        .fixedSize(horizontal: false, vertical: true).padding(.bottom, 4)
                    instruction(1, tr("点下方按钮，再点「开始直播」"))
                    instruction(2, tr("切到目标页面，慢慢上滑"))
                    instruction(3, tr("点顶部红色标记结束直播"))
                }
                .padding(.trailing, typeSize <= .large ? 86 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .trailing) {
                    if typeSize <= .large {
                        PaperIllustration()
                            .frame(width: 150, height: 190)
                            .scaleEffect(0.56)
                            .frame(width: 76, height: 86)
                            .allowsHitTesting(false)
                    }
                }
                actionSeparator
                startButton
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            LinearGradient(
                colors: Color.captureGradient,
                startPoint: .bottomLeading, endPoint: .topTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    // Separate the instructions from the main action without splitting the card.
    private var actionSeparator: some View {
        Capsule()
            .fill(LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .white.opacity(0.34), location: 0.08),
                .init(color: .white.opacity(0.34), location: 0.92),
                .init(color: .clear, location: 1)
            ], startPoint: .leading, endPoint: .trailing))
            .frame(height: 1)
            .padding(.horizontal, 44)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // Keep ReplayKit as the touch target across the whole visible button.
    private var startButton: some View {
        Label(tr("开始滚动截图"), systemImage: "record.circle")
            .font(.headline.bold())
            .foregroundStyle(Color.primaryInk)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color.primaryFill)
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
