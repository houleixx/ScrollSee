import ImageIO
import SwiftUI

struct JoinPicker: View {
    let inputs: [Data]
    let select: (JoinDirection?) -> Void
    @State private var thumbnails = [CGImage]()
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("选择拼接方式").font(.title2.bold())
                    Text("已选 \(inputs.count) 张 · 按选择顺序排列").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button { select(nil) } label: {
                    Image(systemName: "xmark").font(.subheadline.bold())
                        .foregroundStyle(.secondary).frame(width: 34, height: 34)
                        .background(Color.page, in: Circle()).frame(width: 44, height: 44)
                }.accessibilityLabel("取消")
            }
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                option(.vertical, title: "上下拼接", detail: "自动去除重叠")
                option(.horizontal, title: "左右拼接", detail: "等高并排保留")
            }
            Label("拼接后可拖动图片微调接缝", systemImage: "hand.draw")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(20)
        .background(.background, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 18, y: 6)
        .padding(.horizontal, 12).padding(.bottom, 8)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { select(nil) }
        .task { thumbnails = await Self.previews(Array(inputs.prefix(2))) }
    }

    private func option(_ direction: JoinDirection, title: String, detail: String) -> some View {
        let vertical = direction == .vertical
        return Button { select(direction) } label: {
            VStack(spacing: 6) {
                if !typeSize.isAccessibilitySize {
                    let arrangement = vertical ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
                    arrangement {
                        ForEach(0..<2, id: \.self) { index in
                            Color.lagoon.opacity(0.12)
                                .frame(width: vertical ? 68 : 48, height: vertical ? 46 : 74)
                                .overlay {
                                    if thumbnails.indices.contains(index) {
                                        Image(decorative: thumbnails[index], scale: 1)
                                            .resizable().scaledToFill()
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.primary.opacity(0.09)))
                        }
                    }
                    .shadow(color: .black.opacity(0.08), radius: 3, y: 2)
                    .frame(height: 108)
                }
                Label(title, systemImage: vertical ? "arrow.down" : "arrow.right")
                    .font(.headline).foregroundStyle(Color.lagoon)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Color.lagoon.opacity(0.075), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.lagoon.opacity(0.16)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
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
