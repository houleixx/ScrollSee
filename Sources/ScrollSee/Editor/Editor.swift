import Photos
import OSLog
import SwiftUI

private enum Tool: String, CaseIterable {
    case join = "接缝"
    case clean = "消除"
    case crop = "裁剪"
    case hide = "遮挡"
    case outline = "标注"
    case frame = "套壳"
    case watermark = "水印"

    var symbol: String {
        switch self {
        case .join: "rectangle.split.2x1"
        case .clean: "wand.and.stars"
        case .crop: "crop"
        case .hide: "rectangle.dashed"
        case .outline: "pencil.tip"
        case .frame: "iphone"
        case .watermark: "textformat"
        }
    }
}

struct Editor: View {
    @State private var item: Recent
    @State private var saving = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @State private var cleanup = Cleanup()
    @State private var strip: PhotoStrip?
    @State private var manualCuts: [Range<Int>]?
    @State private var joining = false
    @State private var result: UIImage?
    @State private var appliedCleanup: Cleanup?
    @State private var skipped = 0
    @State private var reviewRows = [Int]()
    @State private var reviewIndex = 0
    @State private var working = true
    @State private var tool: Tool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var top = 0.0
    @State private var bottom = 0.0
    @State private var marks = [Mark]()
    @State private var decoration: FrameDecoration?
    @State private var watermark: Watermark?
    @State private var decoratedPreview: UIImage?
    @State private var redo = [Mark]()
    @State private var draft: CGRect?
    @State private var share: URL?
    @State private var showingShare = false
    @State private var message: String?
    @State private var failed: String?
    @State private var zoom = 1.0
    @GestureState private var pinch = 1.0

    init(item: Recent) {
        let edits = item.state.edits
        _item = State(initialValue: item)
        _cleanup = State(initialValue: edits.cleanup)
        _manualCuts = State(initialValue: edits.cuts)
        _top = State(initialValue: edits.top)
        _bottom = State(initialValue: edits.bottom)
        _marks = State(initialValue: edits.marks)
        _decoration = State(initialValue: edits.decoration)
        _watermark = State(initialValue: edits.watermark)
        _redo = State(initialValue: item.state.redo)
    }

    private var edits: Edits {
        Edits(cleanup: cleanup, cuts: manualCuts, top: top, bottom: bottom, marks: marks, decoration: decoration,
              watermark: watermark)
    }

    private struct PreviewKey: Equatable {
        let image: UIImage?
        let edits: Edits
    }

    private var hasDecoration: Bool { decoration != nil || watermark != nil }
    private var showingDecoration: Bool {
        hasDecoration && (tool == nil || tool == .frame || tool == .watermark)
    }
    private var isWebPage: Bool {
        if case .webPage = item.state.kind { return true }
        return false
    }

    @discardableResult private func persist() -> Bool {
        item.state.edits = edits
        item.state.redo = redo
        if let result {
            item.state.thumbnail = export(result, thumbnail: true).pngData()
        } else {
            item.state.thumbnail = nil
        }
        do {
            try item.write()
            return true
        } catch {
            message = "无法保存编辑记录，请检查剩余空间后重试。"
            return false
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if working && result == nil {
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
                        Group {
                            if showingDecoration, let decoratedPreview {
                                framePreview(decoratedPreview)
                            } else {
                                preview(result)
                            }
                        }
                            .clipped()
                            .overlay { Rectangle().strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
                            .overlay {
                                if working {
                                    HStack(spacing: 10) {
                                        ProgressView()
                                        Text("正在更新预览…").font(.subheadline.weight(.medium))
                                    }
                                    .padding(.horizontal, 18).padding(.vertical, 12)
                                    .background(.regularMaterial, in: Capsule())
                                    .allowsHitTesting(false)
                                }
                            }
                            .padding(.horizontal, 14).padding(.top, 8)
                            .background(Color.page)
                        if let strip, strip.duplicates > 0 {
                            Text("已移除 \(strip.duplicates) 张重复截图。").font(.caption).foregroundStyle(.secondary)
                        }
                        if strip != nil, skipped > 0, manualCuts == nil {
                            Text("有 \(skipped) 处未识别重叠，可点「接缝」手动调整。")
                                .font(.caption).foregroundStyle(.secondary)
                        } else if !showingDecoration, !reviewRows.isEmpty, tool == nil || tool == .clean {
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
                    controls(result).disabled(working || saving)
                }
            }
            .navigationTitle("长图预览").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { if persist() { dismiss() } }.disabled(saving)
                }
                if let result {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if zoom > 1 && tool != .crop {
                            Button("适宽", systemImage: "arrow.left.and.right") { zoom = 1 }
                        }
                        Button("复制", systemImage: "doc.on.doc") {
                            guard let data = export(result).pngData() else {
                                message = "图片编码失败"
                                return
                            }
                            UIPasteboard.general.setData(data, forPasteboardType: "public.png")
                            message = "已复制图片"
                        }.disabled(working)
                        Button("分享", systemImage: "square.and.arrow.up") { prepareShare(result) }.disabled(working)
                    }
                }
            }
        }
        .tint(.lagoon)
        .task(id: cleanup) { await render() }
        .task(id: PreviewKey(image: result, edits: edits)) {
            // Coalesce rapid slider and text updates before regenerating the preview.
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            decoratedPreview = if let result, hasDecoration {
                export(result, preview: true)
            } else { nil }
        }
        .interactiveDismissDisabled()
        .onChange(of: phase) {
            if phase == .background { persist() }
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
        .sheet(isPresented: $showingShare, onDismiss: {
            if let share { try? FileManager.default.removeItem(at: share) }
            share = nil
        }) {
            if let share { ShareSheet(file: share) }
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
                .squarePreviewEdges()
                .scrollDisabled(drawing)
                .simultaneousGesture(
                    MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { zoom = min(max(4, ratio * 2), max(1, zoom * $0.magnification)) })
            }
        }.background(Color(uiColor: .secondarySystemBackground))
    }

    private func framePreview(_ image: UIImage) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width * max(1, zoom * pinch)
            ScrollView([.horizontal, .vertical]) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
                    .frame(width: width)
                    .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .squarePreviewEdges()
            .simultaneousGesture(
                MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                    .onEnded { zoom = min(4, max(1, zoom * $0.magnification)) })
        }.background(Color(uiColor: .secondarySystemBackground))
    }

    private func controls(_ image: UIImage) -> some View {
        VStack(spacing: 8) {
            if let tool {
                options(for: tool)
                    .padding(.horizontal, 6)
                    .transition(.opacity)
            }
            HStack(spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    toolRow(availableTools, minWidth: 44)
                    toolRow(availableTools, minWidth: 36)
                    VStack(spacing: 2) {
                        let split = (availableTools.count + 1) / 2
                        toolRow(Array(availableTools.prefix(split)), minWidth: 44)
                        toolRow(Array(availableTools.dropFirst(split)), minWidth: 44)
                    }
                }
                .frame(maxWidth: .infinity)
                Button {
                    Task { await save(image) }
                } label: {
                    toolLabel("保存", symbol: "square.and.arrow.down")
                        .frame(width: 54)
                        .foregroundStyle(.white)
                        .background(Color(red: 0, green: 0.45, blue: 0.41),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("saveTool")
                .disabled(saving)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
    }

    private var availableTools: [Tool] {
        Tool.allCases.filter {
            ($0 != .join || (strip?.images.count ?? 0) > 1) && ($0 != .clean || !isWebPage)
        }
    }

    private func toolRow(_ items: [Tool], minWidth: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                let selected = tool == item
                Button {
                    if item == .join {
                        joining = true
                        return
                    }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                        draft = nil
                        tool = selected ? nil : item
                        if item == .frame || item == .watermark { zoom = 1 }
                    }
                } label: {
                    toolLabel(item.rawValue, symbol: item.symbol, minWidth: minWidth)
                        .foregroundStyle(selected ? Color.lagoon : Color.primary.opacity(0.76))
                        .background {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.lagoon.opacity(selected ? 0.12 : 0))
                                .frame(maxWidth: 54)
                        }
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityHint(selected ? "收起选项，恢复滚动" : "展开选项")
                .accessibilityIdentifier(item == .frame ? "frameTool" : item == .watermark ? "watermarkTool" : item.rawValue)
            }
        }
    }

    private func toolLabel(_ title: String, symbol: String, minWidth: CGFloat = 44) -> some View {
        VStack(spacing: 2.5) {
            Image(systemName: symbol)
                .resizable().scaledToFit()
                .fontWeight(.medium)
                .frame(width: 21, height: 21)
            Text(title).font(.caption.weight(.medium)).fixedSize()
        }
        .padding(.vertical, 6)
        .frame(minWidth: minWidth, maxWidth: .infinity, minHeight: 54)
        .contentShape(Rectangle())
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
        case .frame:
            frameOptions
        case .watermark:
            watermarkOptions
        case .hide, .outline:
            HStack {
                Text("拖动框选，再点「\(tool.rawValue)」恢复滚动").font(.caption)
                Spacer()
                Button("撤销") { if let m = marks.popLast() { redo.append(m) } }.disabled(marks.isEmpty)
                Button("重做") { if let m = redo.popLast() { marks.append(m) } }.disabled(redo.isEmpty)
            }.frame(minHeight: 44)
        }
    }

    private var frameOptions: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    frameOption(nil)
                    ForEach(FrameDecoration.Style.allCases, id: \.self) { style in frameOption(style) }
                }.padding(.vertical, 4)
            }
            if decoration != nil {
                frameSegments("边框宽度", selection: Binding(
                    get: { decoration?.thickness ?? .regular },
                    set: { decoration?.thickness = $0 }
                ), values: FrameDecoration.Thickness.allCases, title: { $0.title })
                .accessibilityIdentifier("frameThickness")
            }
            if decoration?.style.isPhone == true {
                frameSegments("屏幕样式", selection: Binding(
                    get: { decoration?.screenStyle ?? .full },
                    set: { decoration?.screen = $0 == .full ? nil : $0 }
                ), values: FrameDecoration.Screen.allCases, title: { $0.title })
                .accessibilityIdentifier("phoneScreenStyle")
            }
        }
    }

    private func frameSegments<Value: Hashable>(_ label: String, selection: Binding<Value>,
                                                values: [Value], title: @escaping (Value) -> String) -> some View {
        HStack(spacing: 2) {
            ForEach(values, id: \.self) { value in
                let selected = selection.wrappedValue == value
                Button {
                    selection.wrappedValue = value
                } label: {
                    Text(title(value))
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(uiColor: .systemBackground))
                                    .shadow(color: .black.opacity(0.10), radius: 1.5, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier(title(value))
            }
        }
        .padding(3)
        .background(Color(uiColor: .tertiarySystemFill),
                    in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private var watermarkOptions: some View {
        VStack(spacing: 8) {
            HStack {
                Text("添加水印")
                    .onTapGesture { watermark = watermark == nil ? Watermark() : nil }
                    .accessibilityHidden(true)
                Spacer()
                Toggle("添加水印", isOn: Binding(
                    get: { watermark != nil },
                    set: { watermark = $0 ? (watermark ?? Watermark()) : nil }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("添加水印")
                .accessibilityIdentifier("watermarkEnabled")
            }
            if watermark != nil {
                TextField("水印文字", text: Binding(
                    get: { watermark?.text ?? "" },
                    set: { watermark?.text = String($0.prefix(80)) }
                ))
                .textFieldStyle(.roundedBorder)
                .submitLabel(.done)
                .accessibilityIdentifier("watermarkText")
                HStack {
                    Picker("颜色", selection: Binding(
                        get: { watermark?.ink ?? .white },
                        set: { watermark?.ink = $0 }
                    )) {
                        ForEach(Watermark.Ink.allCases, id: \.self) { ink in
                            Text(ink.title).tag(ink)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("watermarkColor")
                    Spacer()
                    Picker("位置", selection: Binding(
                        get: { watermark?.position ?? .bottomRight },
                        set: { watermark?.position = $0 }
                    )) {
                        ForEach(Watermark.Position.allCases, id: \.self) { position in
                            Text(position.title).tag(position)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("watermarkPosition")
                }
                HStack {
                    Text("大小").font(.caption)
                    Slider(value: Binding(
                        get: { watermark?.size ?? 0.04 },
                        set: { watermark?.size = $0 }
                    ), in: 0.02...0.10, step: 0.005)
                    .accessibilityLabel("水印大小")
                    Text("透明度").font(.caption)
                    Slider(value: Binding(
                        get: { watermark?.opacity ?? 0.65 },
                        set: { watermark?.opacity = $0 }
                    ), in: 0.15...1, step: 0.05)
                    .accessibilityLabel("水印透明度")
                }
            }
        }
    }

    private func frameOption(_ style: FrameDecoration.Style?) -> some View {
        let selected = decoration?.style == style
        return Button {
            if let style {
                decoration = FrameDecoration(style: style, thickness: decoration?.thickness ?? .regular,
                                             screen: style.isPhone ? decoration?.screen : nil)
            } else {
                decoration = nil
            }
        } label: {
            VStack(spacing: 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(style.map { Color(cgColor: $0.color) } ?? Color.secondary.opacity(0.12))
                        .frame(width: 44, height: 44)
                    if let style, style.isPhone {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color.black).frame(width: 25, height: 37)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.white).frame(width: 21, height: 31)
                    } else if style != nil {
                        Rectangle().fill(.white).frame(width: 25, height: 30)
                    } else {
                        Image(systemName: "xmark").foregroundStyle(.secondary)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.lagoon : .secondary.opacity(0.45),
                                                                         lineWidth: selected ? 2 : 1))
                Text(style?.title ?? "无").font(.caption).fixedSize()
            }.foregroundStyle(selected ? Color.lagoon : .primary)
                .frame(minWidth: 48)
        }.buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("frame-\(style?.rawValue ?? "none")")
    }

    private func cleanupSwitch(_ title: String, _ value: Binding<Bool>) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.subheadline)
            Toggle(title, isOn: value).labelsHidden()
        }.frame(maxWidth: .infinity)
    }

    private func render() async {
        guard appliedCleanup != cleanup || result == nil else {
            working = false
            return
        }
        working = true
        failed = nil
        do {
            let source = try await item.restore()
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
            appliedCleanup = cleanup
        } catch {
            if Task.isCancelled { return }
            if let appliedCleanup, result != nil {
                cleanup = appliedCleanup
                message = "更新失败，已保留之前的预览。\n" + error.localizedDescription
            } else {
                failed = error.localizedDescription
            }
        }
        working = false
    }

    private func export(_ image: UIImage, thumbnail: Bool = false, preview: Bool = false) -> UIImage {
        if !thumbnail, !preview, top == 0, bottom == 0, marks.isEmpty, !hasDecoration { return image }
        let w = image.size.width
        let h = image.size.height
        let cropTop = floor(h * top)
        let visibleHeight = max(1, floor(h * (1 - top - bottom)))
        let contentSize = CGSize(width: w, height: visibleHeight)
        let layout = decoration?.layout(for: contentSize)
        let canvas = layout?.size ?? contentSize
        let content = layout?.content ?? CGRect(origin: .zero, size: contentSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = decoration?.style.isPhone != true
        let scale: CGFloat = thumbnail ? min(1, 120 / canvas.width, 150 / canvas.height)
            : preview ? min(1, 840 / canvas.width, 8000 / canvas.height) : 1
        let size = CGSize(width: max(1, ceil(canvas.width * scale)), height: max(1, ceil(canvas.height * scale)))
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let ctx = renderer.cgContext
            ctx.scaleBy(x: scale, y: scale)
            if let decoration, let layout { decoration.draw(in: ctx, layout: layout) }
            ctx.saveGState()
            ctx.clip(to: content)
            ctx.translateBy(x: content.minX, y: content.minY - cropTop)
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
            ctx.restoreGState()
            if let watermark {
                drawWatermark(watermark, in: content, context: ctx)
            }
        }
    }

    private func drawWatermark(_ watermark: Watermark, in content: CGRect, context: CGContext) {
        let text = watermark.visibleText
        guard !text.isEmpty else { return }
        let available = watermark.availableRect(in: content)
        guard available.width > 0, available.height > 0 else { return }
        let color: UIColor
        switch watermark.ink {
        case .white: color = .white
        case .black: color = .black
        case .mint: color = UIColor(red: 0.40, green: 0.92, blue: 0.76, alpha: 1)
        }
        func label(fontSize: CGFloat) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [
                .font: UIFont.systemFont(ofSize: max(0.1, fontSize), weight: .semibold),
                .foregroundColor: color,
                .strokeColor: watermark.ink == .black ? UIColor.white : UIColor.black,
                .strokeWidth: -2
            ])
        }
        let initial = min(content.width, content.height) * CGFloat(watermark.size)
        let sample = label(fontSize: initial)
        let measured = sample.size()
        let fit = min(1, available.width / max(1, measured.width), available.height / max(1, measured.height))
        let fitted = label(fontSize: initial * fit)
        let rect = watermark.textRect(size: fitted.size(), in: content)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: content)
        context.setAlpha(CGFloat(watermark.opacity))
        fitted.draw(at: rect.origin)
    }

    private func prepareShare(_ image: UIImage) {
        guard let data = export(image).pngData() else {
            message = "图片编码失败"
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScrollSee-\(UUID().uuidString).png")
        do {
            try data.write(to: url, options: .atomic)
            share = url
            showingShare = true
        } catch {
            message = "无法生成分享文件，请检查剩余空间。"
        }
    }

    private func save(_ image: UIImage) async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            message = "请在设置中允许添加照片"
            return
        }
        let exported = edits
        guard let data = export(image).pngData() else {
            message = "图片编码失败"
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }
            item.state.saved = exported
            if persist() { message = "已保存到相册" }
        } catch { message = error.localizedDescription }
    }
}


private extension View {
    @ViewBuilder func squarePreviewEdges() -> some View {
        if #available(iOS 26, *) {
            scrollEdgeEffectHidden(true, for: .vertical)
        } else {
            self
        }
    }
}
