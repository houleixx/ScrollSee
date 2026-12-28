import ImageIO
import SwiftUI

struct JoinPicker: View {
    let inputs: [Data]
    let select: (JoinDirection?) -> Void
    @State private var thumbnails = [CGImage]()
    @Environment(\.dynamicTypeSize) private var typeSize

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let panel = RoundedRectangle(cornerRadius: 30, style: .continuous)
        let dark = scheme == .dark
        ViewThatFits(in: .vertical) {
            content.fixedSize(horizontal: false, vertical: true)
            ScrollView { content }
        }
        .frame(maxWidth: 430)
        .background(dark ? Color(red: 0.13, green: 0.20, blue: 0.26) : .white, in: panel)
        .clipShape(panel)
        .overlay(panel.strokeBorder(.white.opacity(dark ? 0.76 : 0), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 22, y: 8)
        .padding(15)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { select(nil) }
        .task { thumbnails = await Self.previews(Array(inputs.prefix(2))) }
    }

    private var content: some View {
        VStack(spacing: 18) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("选择拼接方式").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("已选 \(inputs.count) 张 · 按选择顺序排列")
                        .font(.subheadline).foregroundStyle(.primary.opacity(0.8))
                }
                Spacer(minLength: 0)
                Button { select(nil) } label: {
                    Image(systemName: "xmark").font(.subheadline.bold())
                        .foregroundStyle(.primary).frame(width: 36, height: 36)
                        .actionSurface(Circle()).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("取消")
            }
            .padding(.leading, 6)
            VStack(spacing: 12) {
                option(.vertical, title: "上下拼接", detail: "自动去除重叠")
                option(.horizontal, title: "左右拼接", detail: "等高并排保留")
            }
            Text("拼接后可拖动微调接缝").font(.footnote).foregroundStyle(.primary.opacity(0.8))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 22)
    }

    private func option(_ direction: JoinDirection, title: String, detail: String) -> some View {
        let vertical = direction == .vertical
        let fill = vertical ? Color(red: 0.49, green: 0.93, blue: 0.81) : Color(red: 0.72, green: 0.83, blue: 1)
        return Button { select(direction) } label: {
            HStack(spacing: 12) {
                if typeSize <= .xxLarge {
                    preview(vertical: vertical)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.title3.bold())
                    Text(detail).font(.subheadline)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.headline.bold())
            }
            .foregroundStyle(Color(red: 0.04, green: 0.12, blue: 0.17))
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 100)
            .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }

    private func preview(vertical: Bool) -> some View {
        let arrangement = vertical ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
        return arrangement {
            ForEach(0..<2, id: \.self) { index in
                Color.black.opacity(0.09)
                    .frame(width: vertical ? 68 : 42, height: vertical ? 36 : 60)
                    .overlay {
                        if thumbnails.indices.contains(index) {
                            Image(decorative: thumbnails[index], scale: 1).resizable().scaledToFill()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.black.opacity(0.12)))
            }
        }
        .frame(width: 88)
        .accessibilityHidden(true)
    }

    @concurrent private static func previews(_ inputs: [Data]) async -> [CGImage] {
        inputs.compactMap { data in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 320,
            ] as CFDictionary)
        }
    }
}
