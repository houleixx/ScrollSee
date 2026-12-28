import Photos
import OSLog
import SwiftUI

private struct Mark {
    let rect: CGRect
    let hide: Bool
}

private enum Tool: String, CaseIterable {
    case join = "接缝"
    case clean = "消除"
    case crop = "裁剪"
    case hide = "遮挡"
    case outline = "标注"

    var symbol: String {
        switch self {
        case .join: "rectangle.split.2x1"
        case .clean: "wand.and.stars"
        case .crop: "scissors"
        case .hide: "rectangle.fill"
        case .outline: "pencil.tip"
        }
    }
}

struct Editor: View {
    let source: Source
    @Environment(\.dismiss) private var dismiss
    @State private var cleanup = Cleanup()
    @State private var strip: PhotoStrip?
    @State private var manualCuts: [Range<Int>]?
    @State private var joining = false
    @State private var result: UIImage?
    @State private var skipped = 0
    @State private var reviewRows = [Int]()
    @State private var reviewIndex = 0
    @State private var working = true
    @State private var tool: Tool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var top = 0.0
    @State private var bottom = 0.0
    @State private var marks = [Mark]()
    @State private var redo = [Mark]()
    @State private var draft: CGRect?
    @State private var share: UIImage?
    @State private var message: String?
    @State private var failed: String?
    @State private var confirm = false
    @State private var zoom = 1.0
    @GestureState private var pinch = 1.0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if working {
                    Spacer()
                    ProgressView("正在拼接画面…")
                    Spacer()
                } else if let failed {
                    ContentUnavailableView {
                        Label("无法完成拼接", systemImage: "rectangle.on.rectangle.slash")
                    } description: {
                        Text(failed)
                    } actions: {
                        Button("重试") { Task { await render() } }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .controlSize(.large)
                    }
                } else if let result {
                    ScrollViewReader { reader in
                        preview(result)
                            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14))
                            .shadow(color: .black.opacity(0.09), radius: 6, y: 3)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Color.page)
                        if let strip, strip.duplicates > 0 {
                            Text("已移除 \(strip.duplicates) 张重复截图。").font(.caption).foregroundStyle(.secondary)
                        }
                        if strip != nil, skipped > 0, manualCuts == nil {
                            Text("有 \(skipped) 处未识别重叠，可点「接缝」手动调整。")
                                .font(.caption).foregroundStyle(.secondary)
                        } else if !reviewRows.isEmpty, tool == nil || tool == .clean {
                            Button {
                                let row = reviewRows[reviewIndex]
                                withAnimation(reduceMotion ? nil : .easeInOut) {
                                    reader.scrollTo(row, anchor: .center)
                                }
                                reviewIndex = (reviewIndex + 1) % reviewRows.count
                            } label: {
                                Label("部分内容可能缺失，请检查长图", systemImage: "exclamationmark.triangle")
                                Text(reviewRows.count > 1 ? "定位 \(reviewIndex + 1)/\(reviewRows.count)" : "定位")
                                    .bold()
                            }
                            .font(.caption).padding(.vertical, 8)
                        }
                    }
                    Divider()
                    controls(result)
                }
            }
            .navigationTitle("长图预览").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { confirm = true }
                }
                if let result, !working {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if zoom > 1 && tool != .crop {
                            Button("适宽", systemImage: "arrow.left.and.right") { zoom = 1 }
                        }
                        Button("复制", systemImage: "doc.on.doc") {
                            UIPasteboard.general.image = export(result)
                            message = "已复制图片"
                        }
                        Button("分享", systemImage: "square.and.arrow.up") { share = export(result) }
                    }
                }
            }
        }
        .tint(.lagoon)
        .task(id: cleanup) { await render() }
        .confirmationDialog(
            "关闭后清除本次临时素材和编辑，已保存的图片不受影响。", isPresented: $confirm, titleVisibility: .visible
        ) {
            Button("关闭并清除", role: .destructive) { dismiss() }
        }
        .fullScreenCover(isPresented: $joining) {
            if let strip {
                JoinEditor(
                    strip: strip, cuts: manualCuts ?? strip.automatic,
                    hasEdits: top > 0 || bottom > 0 || !marks.isEmpty || !redo.isEmpty
                ) { cuts, image in
                    guard cuts != (manualCuts ?? strip.automatic) else { return }
                    manualCuts = cuts == strip.automatic ? nil : cuts
                    result = image
                    top = 0
                    bottom = 0
                    marks = []
                    redo = []
                    tool = nil
                    zoom = 1
                }
            }
        }
        .sheet(isPresented: Binding(get: { share != nil }, set: { if !$0 { share = nil } })) {
            if let share { ShareSheet(image: share) }
        }
        .alert(
            message ?? "", isPresented: Binding(get: { message != nil }, set: { _ in message = nil })
        ) {
            Button("好") {}
        }
    }

    private func preview(_ image: UIImage) -> some View {
        GeometryReader { proxy in
            let cropping = tool == .crop
            let ratio = image.size.width / image.size.height
            let fit = min(proxy.size.width, max(1, proxy.size.height - 52) * ratio)
            let width = cropping ? fit : proxy.size.width * min(max(4, ratio * 2), max(1, zoom * pinch))
            let height = width * image.size.height / image.size.width
            let drawing = tool == .hide || tool == .outline
            let content = Image(uiImage: image).resizable().frame(width: width, height: height)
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
            if cropping {
                ZStack {
                    content
                    CropHandles(height: height, top: $top, bottom: $bottom)
                }
                .frame(width: proxy.size.width, height: height)
                .coordinateSpace(name: "cropArea")
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            } else {
                ScrollView([.horizontal, .vertical]) {
                    content
                        .overlay(alignment: .topTrailing) {
                            if !drawing {
                                ForEach(reviewRows, id: \.self) { row in
                                    let y = height * CGFloat(row) / image.size.height
                                    VStack(spacing: 0) {
                                        Color.clear.frame(height: max(0, min(height - 44, y - 22)))
                                            .allowsHitTesting(false)
                                        Button {
                                            message = row == Int(image.size.height) - 1
                                                ? "请确认长图末尾是否完整。" : "请检查标记附近是否有漏行或重复内容。"
                                        } label: {
                                            Image(systemName: "exclamationmark.circle.fill")
                                                .symbolRenderingMode(.palette).foregroundStyle(.white, .orange)
                                                .font(.title2).frame(width: 44, height: 44)
                                        }
                                        .accessibilityLabel("检查此处内容").id(row)
                                    }
                                }
                            }
                        }
                        .frame(minHeight: proxy.size.height)
                }
                .scrollDisabled(drawing)
                .simultaneousGesture(
                    MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { zoom = min(max(4, ratio * 2), max(1, zoom * $0.magnification)) })
            }
        }.background(Color(uiColor: .secondarySystemBackground))
    }

    private func controls(_ image: UIImage) -> some View {
        VStack(spacing: 8) {
            if let tool {
                options(for: tool)
                    .padding(.horizontal, 6)
                    .transition(.opacity)
            }
            HStack(spacing: 4) {
                ForEach(Tool.allCases.filter { $0 != .join || (strip?.images.count ?? 0) > 1 }, id: \.self) { item in
                    Button {
                        if item == .join {
                            joining = true
                            return
                        }
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                            draft = nil
                            tool = tool == item ? nil : item
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: item.symbol).font(.title3).frame(height: 22)
                            Text(item.rawValue).font(.caption.weight(.medium))
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(tool == item ? Color.lagoon : Color.secondary)
                        .background(
                            Color.lagoon.opacity(tool == item ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 14)
                        )
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(tool == item ? .isSelected : [])
                    .accessibilityHint(tool == item ? "收起选项，恢复滚动" : "展开选项")
                }
                Button {
                    Task { await save(image) }
                } label: {
                    Text("保存").font(.headline).frame(minWidth: 44, minHeight: 28)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .tint(Color(red: 0, green: 0.45, blue: 0.41)).foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    @ViewBuilder
    private func options(for tool: Tool) -> some View {
        switch tool {
        case .join:
            EmptyView()
        case .clean:
            VStack(spacing: 4) {
                if let strip, !strip.vertical || skipped == strip.images.count - 1 {
                    Toggle("底部指示条", isOn: $cleanup.homeIndicator)
                    Text("适用于纯色或渐变平缓的背景。").font(.caption).foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 4) {
                        cleanupSwitch("底部指示条", $cleanup.homeIndicator)
                        cleanupSwitch("滚动条", $cleanup.bar)
                    }
                    Text("仅用相邻画面补全遮挡，效果取决于重叠范围。").font(.caption).foregroundStyle(.secondary)
                }
            }
        case .crop:
            HStack {
                Text("拖动剪刀裁剪上下边缘").font(.caption)
                Spacer()
                Button("重置裁剪") {
                    top = 0
                    bottom = 0
                }.font(.subheadline).frame(minHeight: 44)
            }
        case .hide, .outline:
            HStack {
                Text("拖动框选，再点「\(tool.rawValue)」恢复滚动").font(.caption)
                Spacer()
                Button("撤销") { if let m = marks.popLast() { redo.append(m) } }.disabled(marks.isEmpty)
                Button("重做") { if let m = redo.popLast() { marks.append(m) } }.disabled(redo.isEmpty)
            }.frame(minHeight: 44)
        }
    }

    private func cleanupSwitch(_ title: String, _ value: Binding<Bool>) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.subheadline)
            Toggle(title, isOn: value).labelsHidden()
        }.frame(maxWidth: .infinity)
    }

    private func render() async {
        working = true
        failed = nil
        result = nil
        do {
            if case .photos(let inputs, let direction) = source {
                let prepared = try await PhotoStrip.prepare(inputs, direction: direction, cleanup: cleanup)
                let image = try await prepared.compose(manualCuts ?? prepared.automatic)
                try Task.checkCancellation()
                strip = prepared
                result = UIImage(cgImage: image)
                skipped = prepared.unmatched
            } else {
                let (image, count, rows) = try await source.renderForReview(cleanup)
                try Task.checkCancellation()
                result = UIImage(cgImage: image)
                reviewRows = rows
                reviewIndex = 0
                #if DEBUG
                Logger().debug("Unmatched capture frames: \(count)")
                #endif
            }
        } catch {
            if Task.isCancelled { return }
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
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }
            message = "已保存到相册"
        } catch { message = error.localizedDescription }
    }
}
