import Photos
import SwiftUI

private struct Mark {
    let rect: CGRect
    let hide: Bool
}

private enum Tool: String, CaseIterable {
    case clean = "消除"
    case crop = "裁剪"
    case hide = "遮挡"
    case outline = "标注"

    var symbol: String {
        switch self {
        case .clean: "wand.and.stars"
        case .crop: "crop"
        case .hide: "rectangle.fill"
        case .outline: "pencil.tip"
        }
    }
}

struct Editor: View {
    let source: Source
    @Environment(\.dismiss) private var dismiss
    @State private var cleanup = Cleanup()
    @State private var result: UIImage?
    @State private var skipped = 0
    @State private var working = true
    @State private var tool = Tool.clean
    @State private var top = 0.0
    @State private var bottom = 0.0
    @State private var marks = [Mark]()
    @State private var redo = [Mark]()
    @State private var draft: CGRect?
    @State private var share: UIImage?
    @State private var message: String?
    @State private var failed: String?
    @State private var canStack = false
    @State private var confirm = false
    @State private var zoom = 1.0
    @GestureState private var pinch = 1.0

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if working {
                    Spacer()
                    ProgressView("正在拼接画面…")
                    Spacer()
                } else if let failed {
                    ContentUnavailableView(
                        "无法完成拼接", systemImage: "rectangle.on.rectangle.slash",
                        description: Text(failed))
                    if canStack {
                        Button("按顺序直接拼接") {
                            cleanup.stackPhotos = true
                        }.buttonStyle(.borderedProminent)
                        Text("保留每张图片的完整内容，不自动去重。").font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("重试") { Task { await render() } }
                } else if let result {
                    preview(result)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .shadow(color: .black.opacity(0.09), radius: 6, y: 3)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .background(Color.page)
                    if skipped > 0 {
                        Text("有 \(skipped) 帧未匹配，请检查首尾及接缝。").font(.caption).foregroundStyle(.orange)
                    }
                    controls
                    Divider()
                    HStack {
                        Button("分享", systemImage: "square.and.arrow.up") { share = export(result) }
                        Spacer()
                        Button("复制", systemImage: "doc.on.doc") {
                            UIPasteboard.general.image = export(result)
                            message = "已复制图片"
                        }
                        Spacer()
                        Button("保存", systemImage: "square.and.arrow.down") {
                            Task { await save(result) }
                        }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                            .tint(Color(red: 0, green: 0.45, blue: 0.41)).foregroundStyle(.white)
                    }.padding(.horizontal, 22)
                }
            }
            .navigationTitle("长图预览").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { confirm = true }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("适宽", systemImage: "arrow.left.and.right") { zoom = 1 }
                        .labelStyle(.iconOnly)
                }
            }
        }
        .tint(.lagoon)
        .task(id: cleanup) { await render() }
        .confirmationDialog("关闭后清除本次临时素材和编辑，已保存的图片不受影响。", isPresented: $confirm, titleVisibility: .visible) {
            Button("关闭并清除", role: .destructive) { dismiss() }
        }
        .sheet(isPresented: Binding(get: { share != nil }, set: { if !$0 { share = nil } })) {
            if let share { ShareSheet(image: share) }
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { _ in message = nil })) {
            Button("好") {}
        }
    }

    private func preview(_ image: UIImage) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width * min(4, max(1, zoom * pinch))
            let height = width * image.size.height / image.size.width
            let drawing = tool == .hide || tool == .outline
            ScrollView([.horizontal, .vertical]) {
                Image(uiImage: image).resizable().frame(width: width, height: height)
                    .overlay {
                        Canvas { context, _ in
                            for mark in marks + (draft.map { [Mark(rect: $0, hide: tool == .hide)] } ?? []) {
                                let path = Path(mark.rect.applying(.init(scaleX: width, y: height)))
                                if mark.hide {
                                    context.fill(path, with: .color(.black))
                                } else {
                                    context.stroke(path, with: .color(.red), lineWidth: width / 120)
                                }
                            }
                            for (y, h) in [(0.0, top), (1 - bottom, bottom)] {
                                context.fill(
                                    Path(CGRect(x: 0, y: height * y, width: width, height: height * h)),
                                    with: .color(.black.opacity(0.72)))
                            }
                        }.allowsHitTesting(false)
                    }
                    .overlay {
                        if drawing {
                            Color.clear.contentShape(Rectangle()).gesture(
                                DragGesture(minimumDistance: 2)
                                    .onChanged { value in
                                        let a = value.startLocation
                                        let b = value.location
                                        draft = CGRect(
                                            x: a.x / width, y: a.y / height, width: (b.x - a.x) / width,
                                            height: (b.y - a.y) / height
                                        )
                                        .standardized.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                                    }
                                    .onEnded { _ in
                                        if let draft, !draft.isEmpty {
                                            marks.append(Mark(rect: draft, hide: tool == .hide))
                                            redo = []
                                        }
                                        draft = nil
                                    })
                        }
                    }
            }.scrollDisabled(drawing)
                .simultaneousGesture(
                    MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { zoom = min(4, max(1, zoom * $0.magnification)) })
        }.background(Color(uiColor: .secondarySystemBackground))
    }

    private var controls: some View {
        VStack(spacing: 12) {
            switch tool {
            case .clean:
                if cleanup.stackPhotos {
                    Text("已按顺序拼接，未去重或消除遮挡。").font(.footnote).foregroundStyle(.secondary)
                } else {
                    HStack {
                        Toggle("滚动条", isOn: $cleanup.bar)
                        Spacer(minLength: 32)
                        Toggle("小白点", isOn: $cleanup.dot)
                    }
                    Text("仅用相邻画面补全遮挡，效果取决于重叠范围。").font(.caption).foregroundStyle(.secondary)
                }
            case .crop:
                HStack {
                    Text("顶部")
                    Slider(value: $top, in: 0...max(0.01, 0.98 - bottom))
                }
                HStack {
                    Text("底部")
                    Slider(value: $bottom, in: 0...max(0.01, 0.98 - top))
                }
                Button("重置裁剪") {
                    top = 0
                    bottom = 0
                }
            case .hide, .outline:
                HStack {
                    Text("拖动框选，切回消除可滚动").font(.caption)
                    Spacer()
                    Button("撤销") { if let m = marks.popLast() { redo.append(m) } }.disabled(marks.isEmpty)
                    Button("重做") { if let m = redo.popLast() { marks.append(m) } }.disabled(redo.isEmpty)
                }
            }
            HStack(spacing: 6) {
                ForEach(Tool.allCases, id: \.self) { item in
                    Button {
                        tool = item
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: item.symbol).font(.title3).frame(height: 24)
                            Text(item.rawValue).font(.caption.weight(.medium))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 7)
                        .foregroundStyle(tool == item ? Color.lagoon : Color.secondary)
                        .background(
                            Color.lagoon.opacity(tool == item ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 14))
                    }.accessibilityAddTraits(tool == item ? .isSelected : [])
                }
            }
        }.padding(.horizontal, 20)
    }

    private func render() async {
        working = true
        canStack = false
        failed = nil
        result = nil
        do {
            let (image, count) = try await source.render(cleanup)
            try Task.checkCancellation()
            result = UIImage(cgImage: image)
            skipped = count
        } catch {
            if Task.isCancelled { return }
            if case .photos(let images) = source, images.count > 1, !cleanup.stackPhotos,
                (error as? StitchError) == .overlap
            {
                canStack = true
            }
            failed = error.localizedDescription
        }
        working = false
    }

    private func export(_ image: UIImage) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: w, height: max(1, floor(h * (1 - top - bottom))))
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let ctx = renderer.cgContext
            ctx.translateBy(x: 0, y: -floor(h * top))
            image.draw(at: .zero)
            for mark in marks {
                let rect = mark.rect.applying(.init(scaleX: w, y: h))
                if mark.hide {
                    ctx.setFillColor(UIColor.black.cgColor)
                    ctx.fill(rect.integral)
                } else {
                    ctx.setStrokeColor(UIColor.red.cgColor)
                    ctx.stroke(rect, width: w / 120)
                }
            }
        }
    }

    private func save(_ image: UIImage) async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            message = "请在设置中允许添加照片"
            return
        }
        guard let data = export(image).pngData() else {
            message = "图片编码失败"
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }
            message = "已保存到相册"
        } catch { message = error.localizedDescription }
    }
}
