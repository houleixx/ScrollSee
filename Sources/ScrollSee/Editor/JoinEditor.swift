import SwiftUI

struct JoinEditor: View {
    let strip: PhotoStrip
    let original: [Range<Int>]
    @State private var cuts: [Range<Int>]
    let hasEdits: Bool
    let apply: ([Range<Int>], UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    init(
        strip: PhotoStrip, cuts: [Range<Int>], hasEdits: Bool,
        apply: @escaping ([Range<Int>], UIImage) -> Void
    ) {
        self.strip = strip
        original = cuts
        _cuts = State(initialValue: cuts)
        self.hasEdits = hasEdits
        self.apply = apply
    }

    @State private var index = 0
    @State private var confirm = false
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    Button("上一处") { index -= 1 }.disabled(index == 0)
                    Spacer()
                    Text("接缝 \(index + 1) / \(cuts.count - 1)").monospacedDigit()
                    Spacer()
                    Button("下一处") { index += 1 }.disabled(index + 2 == cuts.count)
                }.buttonStyle(ActionStyle(pill: true)).padding(.horizontal)
                GeometryReader { proxy in
                    let vertical = strip.vertical
                    let layout =
                        vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                    let size = proxy.size
                    let cross = vertical ? size.width : size.height
                    let side = vertical ? strip.images[0].width : strip.images[0].height
                    layout {
                        forSide(index, first: true, scale: cross / CGFloat(side))
                        forSide(index + 1, first: false, scale: cross / CGFloat(side))
                    }
                    .id(index)
                    .overlay {
                        Rectangle().fill(Color.lagoon)
                            .frame(width: vertical ? size.width : 2, height: vertical ? 2 : size.height)
                            .allowsHitTesting(false)
                    }
                }.background(Color.page)
                Text(strip.vertical ? "分别上下拖动两张图，让内容在绿线处衔接" : "分别左右拖动两张图，让内容在绿线处衔接")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("重置全部接缝") { cuts = strip.automatic }
                    .buttonStyle(ActionStyle(pill: true)).disabled(cuts == strip.automatic)
            }
            .navigationTitle("调整拼接").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        if cuts == original { dismiss() } else if hasEdits { confirm = true } else { finish() }
                    }
                }
            }
            .disabled(busy)
            .overlay { if busy { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
            .confirmationDialog(
                "调整接缝会改变图片位置，并清除现有裁剪和标记。", isPresented: $confirm, titleVisibility: .visible
            ) {
                Button("清除编辑并应用", role: .destructive) { finish() }
            }
            .alert("无法合成，请调整接缝后重试", isPresented: $failed) { Button("好") {} }
        }.tint(.lagoon)
    }

    private func forSide(_ i: Int, first: Bool, scale: CGFloat) -> some View {
        JoinSide(
            image: strip.images[i], vertical: strip.vertical, first: first, scale: scale, range: $cuts[i])
    }

    private func finish() {
        busy = true
        Task {
            defer { busy = false }
            do {
                let image = try await strip.compose(cuts)
                apply(cuts, UIImage(cgImage: image))
                dismiss()
            } catch { failed = true }
        }
    }
}

private struct JoinSide: View {
    let image: CGImage
    let vertical: Bool
    let first: Bool
    let scale: CGFloat
    @Binding var range: Range<Int>
    @State private var origin: Int?

    private var edge: Int { first ? range.upperBound : range.lowerBound }
    private var length: Int { vertical ? image.height : image.width }

    var body: some View {
        GeometryReader { proxy in
            let width = CGFloat(image.width) * scale
            let height = CGFloat(image.height) * scale
            let visible = CGFloat(range.count) * scale
            let end = first ? (vertical ? proxy.size.height : proxy.size.width) : visible
            let start = end - visible
            Image(decorative: image, scale: 1)
                .resizable().frame(width: width, height: height)
                .offset(
                    x: vertical ? 0 : -CGFloat(range.lowerBound) * scale,
                    y: vertical ? -CGFloat(range.lowerBound) * scale : 0
                )
                .frame(
                    width: vertical ? width : visible, height: vertical ? visible : height,
                    alignment: .topLeading
                )
                .clipped()
                .offset(x: vertical ? 0 : start, y: vertical ? start : 0)
        }
        .clipped()
        .overlay(
            alignment: vertical
                ? (first ? .bottomTrailing : .topTrailing) : (first ? .bottomTrailing : .bottomLeading)
        ) {
            Image(systemName: vertical ? "arrow.up.and.down" : "arrow.left.and.right")
                .foregroundStyle(.white).frame(width: 38, height: 38).background(
                    .black.opacity(0.65), in: Circle()
                )
                .padding(10)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(coordinateSpace: .global)
                .onChanged { drag in
                    if origin == nil { origin = edge }
                    let movement = vertical ? drag.translation.height : drag.translation.width
                    move((origin ?? edge) - Int((movement / scale).rounded()))
                }
                .onEnded { _ in origin = nil }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(vertical ? (first ? "上图底边" : "下图顶边") : (first ? "左图右边" : "右图左边"))
        .accessibilityValue("\(edge) 像素")
        .accessibilityAdjustableAction { move(edge + ($0 == .increment ? 1 : -1)) }
    }

    private func move(_ edge: Int) {
        if first {
            range = range.lowerBound..<min(length, max(range.lowerBound + 1, edge))
        } else {
            range = max(0, min(range.upperBound - 1, edge))..<range.upperBound
        }
    }
}
