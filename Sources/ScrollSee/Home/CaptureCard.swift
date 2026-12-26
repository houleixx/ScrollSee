import SwiftUI

struct CaptureCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("滚动截图").font(.title.bold())
            Text("录制开始后，切换页面\n并缓慢向上滑动。")
                .font(.subheadline).lineSpacing(3).foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                CapturePicker().frame(width: 54, height: 54)
                    .offset(x: -5, y: -5).background(.white, in: Circle()).clipShape(Circle())
                Image(systemName: "arrow.left").font(.footnote.bold())
                Text("开始录制").font(.footnote.weight(.medium))
            }.padding(.top, 4)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(alignment: .trailing) {
            if typeSize <= .large {
                GeometryReader { geo in
                    if geo.size.width >= 346 {
                        PaperIllustration()
                            .frame(width: 138, height: 190)
                            .position(x: geo.size.width - 82, y: geo.size.height / 2)
                    }
                }
            }
        }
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
