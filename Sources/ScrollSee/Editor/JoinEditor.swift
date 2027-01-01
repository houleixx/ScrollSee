import SwiftUI

struct JoinEditor: View {
    let strip: PhotoStrip
    let original: [Range<Int>]
    @State private var cuts: [Range<Int>]
    let hasEdits: Bool
    let apply: ([Range<Int>], CGImage) -> Void
    @Environment(\.dismiss) private var dismiss
    init(
        strip: PhotoStrip, cuts: [Range<Int>], hasEdits: Bool,
        apply: @escaping ([Range<Int>], CGImage) -> Void
    ) {
        self.strip = strip
        original = cuts
        _cuts = State(initialValue: cuts)
        _index = State(initialValue: cuts.indices.first { strip.needsReview(at: $0, cuts: cuts) } ?? 0)
        self.hasEdits = hasEdits
        self.apply = apply
    }

    @State private var index = 0
    @State private var confirm = false
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button(tr("上一处")) { index -= 1 }.disabled(index == 0)
                Spacer()
                Text(String(format: tr("接缝 %lld / %lld"), index + 1, cuts.count - 1)).monospacedDigit()
                Spacer()
                Button(tr("下一处")) { index += 1 }.disabled(index + 2 == cuts.count)
            }.padding(.horizontal)
            if strip.needsReview(at: index, cuts: cuts) {
                Label(tr("未确认重叠，已保留两张原图"), systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Color.detailInk)
            }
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
            Text(strip.vertical ? tr("分别上下拖动两张图，让内容在绿线处衔接") : tr("分别左右拖动两张图，让内容在绿线处衔接"))
                .font(.subheadline).foregroundStyle(Color.detailInk)
            Button(tr("重置全部接缝")) { cuts = strip.automatic }
                .frame(minHeight: 44).disabled(cuts == strip.automatic)
        }
        .background(Color.screen)
        .navigationTitle(tr("调整拼接")).navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Button(tr("取消")) { dismiss() }.tint(.dismissInk) }
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("完成")) {
                    if cuts == original { dismiss() } else if hasEdits { confirm = true } else { finish() }
                }
            }
        }
        .disabled(busy)
        .overlay { if busy { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .confirmationDialog(
            tr("调整接缝会改变图片位置，并清除现有裁剪和标记。"), isPresented: $confirm, titleVisibility: .visible
        ) {
            Button(tr("清除编辑并应用"), role: .destructive) { finish() }
        }
        .alert(tr("无法合成，请调整接缝后重试"), isPresented: $failed) { Button(tr("好")) {} }
        .tint(.flatAction)
        .nativePageBack(enabled: !busy && !confirm && !failed)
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
                apply(cuts, image)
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
        // Leave the screen's leading edge available to the real UIKit
        // navigation pan. A drag that starts on the seam image outside this
        // small strip still adjusts the same edge, including moving into it.
        .overlay {
            GeometryReader { region in
                let inset = min(region.size.width,
                                max(0, 20 - region.frame(in: .global).minX))
                Color.clear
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
                    .padding(.leading, inset)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(vertical ? (first ? tr("上图底边") : tr("下图顶边")) : (first ? tr("左图右边") : tr("右图左边")))
        .accessibilityValue(String(format: tr("%lld 像素"), edge))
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
