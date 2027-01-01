import Photos
import SwiftUI
import UserNotifications

private enum Tool: String, CaseIterable {
    case join = "接缝"
    case clean = "消除"
    case crop = "裁剪"
    case hide = "遮挡"
    case outline = "标注"
    case frame = "套壳"
    case watermark = "水印"

    var symbol: String? {
        switch self {
        case .join: "rectangle.split.2x1"
        case .clean: "eraser"
        case .crop: "crop"
        case .hide: "rectangle.dashed"
        case .outline: "pencil.tip"
        case .frame: "iphone"
        case .watermark: nil
        }
    }
}

private extension Watermark.Ink {
    var color: UIColor {
        switch self {
        case .teal: UIColor(red: 0, green: 0.39, blue: 0.36, alpha: 1)
        case .white: .white
        case .black: .black
        case .mint: UIColor(red: 0.40, green: 0.92, blue: 0.76, alpha: 1)
        case .red: UIColor(red: 0.90, green: 0.14, blue: 0.18, alpha: 1)
        }
    }
}

private extension Watermark {
    var textColor: UIColor {
        guard let rgb = customColor else { return ink.color }
        return UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
    }
}

struct Editor: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isSceneCaptured) private var screenCaptured
    @State private var item: Recent
    @State private var saving = false
    @State private var confirmDelete = false
    @State private var deleted = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @State private var cleanup = Cleanup()
    private struct LoadedImage {
        let base: Recent.Base
        let image: UIImage

        init(_ base: Recent.Base) {
            self.base = base
            image = UIImage(cgImage: base.image)
        }
    }

    @State private var loaded: LoadedImage?
    private var result: UIImage? { loaded?.image }
    private var strip: PhotoStrip? { loaded?.base.strip }
    private var skipped: Int { loaded?.base.skipped ?? 0 }
    private var reviewRows: [Int] { loaded?.base.reviewRows ?? [] }
    @State private var manualCuts: [Range<Int>]?
    @State private var joining = false
    @State private var reviewIndex = 0
    @State private var working = true
    @State private var tool: Tool?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var top = 0.0
    @State private var bottom = 0.0
    @State private var marks = [Mark]()
    @State private var decoration: FrameDecoration?
    @State private var watermark: Watermark?
    @State private var watermarkTextFocused = false
    @State private var decoratedPreview: UIImage?
    @State private var redo = [Mark]()
    @State private var draft: CGRect?
    @State private var copyCount = 0
    @State private var copied = false
    private struct ShareFile: Identifiable {
        let url: URL
        var id: URL { url }
    }
    @State private var share: ShareFile?
    @State private var shareCleanupURL: URL?
    @State private var message: String?
    @State private var failed: String?
    @State private var zoom = 1.0
    @GestureState private var pinch = 1.0

    private let newRecording: Bool
    @AppStorage("captureNotificationReminderShown") private var reminderShown = false
    @State private var showReminder = false
    @Environment(\.openURL) private var openURL

    init(item: Recent, newRecording: Bool) {
        self.newRecording = newRecording
        let edits = item.state.edits
        _item = State(initialValue: item)
        if let base = item.cachedBase(cleanup: edits.cleanup, cuts: edits.cuts) {
            _loaded = State(initialValue: LoadedImage(base))
            _working = State(initialValue: false)
        }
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
        guard !deleted else { return true }
        item.state.edits = edits
        item.state.redo = redo
        if let result {
            item.state.thumbnail = export(result, thumbnail: true).pngData()
        }
        do {
            try item.write()
            return true
        } catch {
            message = tr("无法保存编辑记录，请检查剩余空间后重试。")
            return false
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if case .recording = item.state.kind, screenCaptured {
                    Label(tr("采集已完成。如仍在录屏，请点顶部红色标记结束。"), systemImage: "record.circle")
                        .font(.subheadline)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(.thinMaterial)
                }
                if working && result == nil {
                    Spacer()
                    if let data = item.state.thumbnail, let thumbnail = UIImage(data: data) {
                        Image(uiImage: thumbnail).resizable().scaledToFit()
                            .frame(maxWidth: 120, maxHeight: 150)
                            .accessibilityHidden(true)
                        ProgressView(tr("正在载入长图…")).padding(.top, 12)
                    } else {
                        ProgressView(tr("正在拼接画面…"))
                    }
                    Spacer()
                } else if let failed {
                    ContentUnavailableView {
                        Label(tr("无法完成拼接"), systemImage: "rectangle.on.rectangle.slash")
                    } description: {
                        Text(failed)
                    } actions: {
                        Button(tr("重试")) { Task { await render() } }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.primaryFill)
                            .foregroundStyle(Color.primaryInk)
                            .buttonBorderShape(.capsule)
                            .controlSize(.large)
                            .overlay(Capsule().strokeBorder(Color.buttonEdge, lineWidth: 1))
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
                                        Text(tr("正在更新预览…")).font(.subheadline.weight(.medium))
                                    }
                                    .padding(.horizontal, 18).padding(.vertical, 12)
                                    .background(.regularMaterial, in: Capsule())
                                    .allowsHitTesting(false)
                                }
                            }
                            .padding(.horizontal, 14).padding(.top, 8)
                            .background(Color.page)
                        if let strip, strip.duplicates > 0 {
                            Text(String(format: tr("已移除 %lld 张重复截图。"), strip.duplicates)).font(.caption).foregroundStyle(Color.detailInk)
                        }
                        if strip != nil, skipped > 0, manualCuts == nil {
                            Text(String(format: tr("有 %lld 处未识别重叠，可点「接缝」手动调整。"), skipped))
                                .font(.caption).foregroundStyle(Color.detailInk)
                        } else if !showingDecoration, !reviewRows.isEmpty, tool == nil || tool == .clean {
                            Button {
                                let row = reviewRows[reviewIndex]
                                withAnimation(reduceMotion ? nil : .easeInOut) {
                                    reader.scrollTo(row, anchor: .center)
                                }
                                reviewIndex = (reviewIndex + 1) % reviewRows.count
                            } label: {
                                Label(tr("部分内容可能缺失，请检查长图"), systemImage: "exclamationmark.triangle")
                                Text(reviewRows.count > 1 ? String(format: tr("定位 %lld/%lld"), reviewIndex + 1, reviewRows.count) : tr("定位"))
                                    .bold()
                            }
                            .font(.caption).padding(.vertical, 8)
                        }
                    }
                    Divider()
                        .overlay(colorScheme == .dark ? Color.white.opacity(0.26) : Color.clear)
                    controls(result)
                        .background(colorScheme == .dark ? Color.panel : Color.clear)
                        .disabled(working || saving)
                }
            }
            .background(Color.screen)
            .navigationTitle(tr("长图预览")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("关闭"), action: closePreview)
                        .tint(Color.dismissInk)
                        .disabled(saving)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 0) {
                        if let result {
                            if zoom > 1 && tool != .crop {
                                previewAction(tr("适宽"), symbol: "arrow.left.and.right") { zoom = 1 }
                            }
                            previewAction(tr("复制"), symbol: copied ? "checkmark.circle.fill" : "doc.on.doc") {
                                guard let data = export(result).pngData() else {
                                    message = tr("图片编码失败")
                                    return
                                }
                                UIPasteboard.general.setData(data, forPasteboardType: "public.png")
                                copyCount += 1
                                copied = true
                                UIAccessibility.post(notification: .announcement, argument: tr("已复制图片"))
                            }
                            .disabled(working)
                            previewAction(tr("分享"), symbol: "square.and.arrow.up") { prepareShare(result) }
                                .disabled(working)
                        }
                        previewAction(tr("删除"), symbol: "trash") { confirmDelete = true }
                            .accessibilityIdentifier("deletePreview")
                            .disabled(working || saving || deleted)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .tint(.flatAction)
        .sensoryFeedback(.success, trigger: copyCount)
        .task(id: copyCount) {
            guard copied else { return }
            do { try await Task.sleep(for: .seconds(1.6)) }
            catch { return }
            copied = false
        }
        .task(id: cleanup) { await render() }
        .task(id: newRecording && loaded != nil && phase == .active) {
            guard newRecording, loaded != nil, phase == .active, !reminderShown else { return }
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard !Task.isCancelled, settings.authorizationStatus == .denied,
                  message == nil, shareCleanupURL == nil, !saving, !confirmDelete, !deleted, tool == nil else { return }
            reminderShown = true
            showReminder = true
        }
        .alert(tr("开启截图完成通知？"), isPresented: $showReminder) {
            Button(tr("暂不开启"), role: .cancel) {}
            Button(tr("去开启")) {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    openURL(url)
                }
            }
        } message: {
            Text(tr("下次滚动截图完成后，轻点通知就能查看长图。"))
        }
        .task(id: PreviewKey(image: result, edits: edits)) {
            // Coalesce rapid slider and text updates before regenerating the preview.
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            decoratedPreview = if let result, hasDecoration {
                export(result, preview: true)
            } else { nil }
        }
        .interactiveDismissDisabled()
        .edgeSwipeClose(enabled: !saving && !deleted && !joining && share == nil && !confirmDelete && !showReminder && message == nil,
                        action: closePreview)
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
                    let base = Recent.Base(image: image, strip: strip, skipped: strip.unmatched,
                                           reviewRows: [], cleanup: cleanup, cuts: manualCuts)
                    loaded = LoadedImage(base)
                    item.remember(base)
                    top = 0
                    bottom = 0
                    marks = []
                    redo = []
                    tool = nil
                    zoom = 1
                }
            }
        }
        .sheet(item: $share, onDismiss: {
            if let shareCleanupURL { try? FileManager.default.removeItem(at: shareCleanupURL) }
            shareCleanupURL = nil
        }) { file in
            ShareSheet(file: file.url)
        }
        .alert(tr("删除这张截图？"), isPresented: $confirmDelete) {
            Button(tr("删除"), role: .destructive) {
                guard !working, !saving, !deleted else { return }
                do {
                    try item.delete()
                    deleted = true
                    dismiss()
                } catch {
                    message = error.localizedDescription
                }
            }
            Button(tr("取消"), role: .cancel) {}
        } message: {
            Text(tr("本机素材和编辑记录将永久删除。相册里的原图、视频和已保存图片不受影响。"))
        }
        .alert(
            message ?? "", isPresented: Binding(get: { message != nil }, set: { _ in message = nil })
        ) {
            Button(tr("好")) {}
        }
    }

    private func closePreview() {
        guard !saving, !deleted else { return }
        watermarkTextFocused = false
        if persist() { dismiss() }
    }

    private func previewAction(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            watermarkTextFocused = false
            action()
        } label: {
            Image(systemName: symbol)
                .resizable().scaledToFit()
                .fontWeight(.medium)
                .frame(width: 22, height: 22)
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(Color.flatAction)
        .accessibilityLabel(Text(title))
    }

    private func preview(_ image: UIImage) -> some View {
        GeometryReader { proxy in
            let cropping = tool == .crop
            let ratio = image.size.width / image.size.height
            let fit = min(proxy.size.width, max(1, proxy.size.height - 2 * CropHandles.verticalInset) * ratio)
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
                                                ? tr("请确认长图末尾是否完整。") : tr("请检查标记附近是否有漏行或重复内容。")
                                        } label: {
                                            Image(systemName: "exclamationmark.circle.fill")
                                                .symbolRenderingMode(.palette).foregroundStyle(.white, .orange)
                                                .font(.title2).frame(width: 44, height: 44)
                                        }
                                        .accessibilityLabel(tr("检查此处内容")).id(row)
                                    }
                                }
                            }
                        }
                        .frame(minHeight: proxy.size.height)
                }
                .squarePreviewEdges()
                .accessibilityIdentifier("longImagePreview")
                .simultaneousGesture(TapGesture().onEnded { watermarkTextFocused = false },
                                     including: watermarkTextFocused ? .all : .subviews)
                .scrollDisabled(drawing)
                .simultaneousGesture(
                    MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { zoom = min(max(4, ratio * 2), max(1, zoom * $0.magnification)) })
            }
        }.background(Color.canvas)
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
            .accessibilityIdentifier("longImagePreview")
            .simultaneousGesture(TapGesture().onEnded { watermarkTextFocused = false },
                                 including: watermarkTextFocused ? .all : .subviews)
            .simultaneousGesture(
                MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                    .onEnded { zoom = min(4, max(1, zoom * $0.magnification)) })
        }.background(Color.canvas)
    }

    private func controls(_ image: UIImage) -> some View {
        VStack(spacing: 8) {
            if let tool {
                options(for: tool)
                    .padding(.horizontal, 6)
                    .transition(.opacity)
                Divider().padding(.horizontal, 4)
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
                    watermarkTextFocused = false
                    Task { await save(image) }
                } label: {
                    toolLabel(tr("保存"), symbol: "square.and.arrow.down")
                        .frame(width: 54)
                        .foregroundStyle(.white)
                        .background(Color.saveFill,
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

    private func toolRow(_ items: [Tool], minWidth: CGFloat) -> EditorToolRow {
        EditorToolRow(items: items, minWidth: minWidth, tool: tool) { item in
            watermarkTextFocused = false
            if item == .join {
                joining = true
                return
            }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                draft = nil
                tool = tool == item ? nil : item
                if item == .frame || item == .watermark { zoom = 1 }
            }
        }
    }

    private var availableTools: [Tool] {
        Tool.allCases.filter {
            ($0 != .join || (strip?.images.count ?? 0) > 1) && ($0 != .clean || !isWebPage)
        }
    }

    @ViewBuilder
    private func options(for tool: Tool) -> some View {
        switch tool {
        case .join:
            EmptyView()
        case .clean:
            VStack(spacing: 4) {
                if let strip, !strip.vertical || skipped == strip.images.count - 1 {
                    Toggle(tr("底部指示条"), isOn: $cleanup.homeIndicator)
                    Text(tr("适用于纯色或渐变平缓的背景。")).font(.caption).foregroundStyle(Color.detailInk)
                } else {
                    HStack(spacing: 4) {
                        cleanupSwitch(tr("底部指示条"), $cleanup.homeIndicator)
                        cleanupSwitch(tr("滚动条"), $cleanup.bar)
                    }
                    Text(tr("优先用相邻画面补全，纯色边缘可自动修复。")).font(.caption).foregroundStyle(Color.detailInk)
                }
            }
        case .crop:
            HStack {
                Text(tr("拖动剪刀裁剪上下边缘")).font(.caption)
                Spacer()
                Button(tr("重置裁剪")) {
                    top = 0
                    bottom = 0
                }.font(.subheadline).frame(minHeight: 44)
            }
        case .frame:
            FrameOptions(decoration: $decoration)
        case .watermark:
            WatermarkOptions(watermark: $watermark, isTextEditing: $watermarkTextFocused)
        case .hide, .outline:
            HStack {
                Text(String(format: tr("拖动框选，再点「%@」恢复滚动"), tr(tool.rawValue))).font(.caption)
                Spacer()
                Button(tr("撤销")) { if let m = marks.popLast() { redo.append(m) } }.disabled(marks.isEmpty)
                Button(tr("重做")) { if let m = redo.popLast() { marks.append(m) } }.disabled(redo.isEmpty)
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
        guard loaded?.base.cleanup != cleanup else {
            working = false
            return
        }
        working = true
        failed = nil
        do {
            let base = try await item.renderBase(cleanup: cleanup, cuts: manualCuts)
            try Task.checkCancellation()
            loaded = LoadedImage(base)
            reviewIndex = 0
        } catch {
            if Task.isCancelled { return }
            if let loaded {
                cleanup = loaded.base.cleanup
                message = tr("更新失败，已保留之前的预览。\n") + error.localizedDescription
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
        var cropTop = floor(h * top)
        var visibleHeight = max(1, floor(h * (1 - top - bottom)))
        if !isWebPage, cropTop == 0, let decoration, let source = image.cgImage {
            let status = CGFloat(decoration.capturedStatusHeight(in: source))
            if status > 0, visibleHeight > status + w,
               !marks.contains(where: { $0.rect.minY * h < status + w / 120 }) {
                cropTop += status
                visibleHeight -= status
            }
        }
        let contentSize = CGSize(width: w, height: visibleHeight)
        let layout = decoration?.layout(for: contentSize, source: marks.isEmpty ? image.cgImage : nil, cropTop: Int(cropTop))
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
            if let decoration, let layout {
                decoration.draw(in: ctx, layout: layout, source: image.cgImage, cropTop: Int(cropTop))
            }
            ctx.saveGState()
            if let layout, layout.screenRadius > 0 {
                ctx.addPath(layout.screenPath)
                ctx.clip()
            }
            // Keep the screen clip active for both the image and watermark.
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
            ctx.restoreGState()
        }
    }

    private func drawWatermark(_ watermark: Watermark, in content: CGRect, context: CGContext) {
        let text = watermark.visibleText
        guard !text.isEmpty else { return }
        let available = watermark.availableRect(in: content)
        guard available.width > 0, available.height > 0 else { return }
        let color = watermark.textColor
        func label(fontSize: CGFloat) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [
                .font: UIFont.systemFont(ofSize: max(0.1, fontSize), weight: .semibold),
                .foregroundColor: color,
                .strokeColor: watermark.needsLightOutline ? UIColor.white : UIColor.black,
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
        guard share == nil, shareCleanupURL == nil else { return }
        guard let data = export(image).pngData() else {
            message = tr("图片编码失败")
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScrollSee-\(UUID().uuidString).png")
        do {
            try data.write(to: url, options: .atomic)
            shareCleanupURL = url
            share = ShareFile(url: url)
        } catch {
            message = tr("无法生成分享文件，请检查剩余空间。")
        }
    }

    private func save(_ image: UIImage) async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            message = tr("请在设置中允许添加照片")
            return
        }
        let exported = edits
        guard let data = export(image).pngData() else {
            message = tr("图片编码失败")
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }
            item.state.saved = exported
            if persist() { message = tr("已保存到相册") }
        } catch { message = error.localizedDescription }
    }
}

// Separate view bodies keep the editor's layout stack small on iPhone.
private struct EditorToolRow: View {
    let items: [Tool]
    let minWidth: CGFloat
    let tool: Tool?
    let select: (Tool) -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 0) {
            // iOS 18 can evaluate lazy ForEach content off the main actor while
            // measuring ViewThatFits. Build these fixed controls eagerly instead.
            if items.contains(.join) { toolButton(.join, minWidth: minWidth) }
            if items.contains(.clean) { toolButton(.clean, minWidth: minWidth) }
            if items.contains(.crop) { toolButton(.crop, minWidth: minWidth) }
            if items.contains(.hide) { toolButton(.hide, minWidth: minWidth) }
            if items.contains(.outline) { toolButton(.outline, minWidth: minWidth) }
            if items.contains(.frame) { toolButton(.frame, minWidth: minWidth) }
            if items.contains(.watermark) { toolButton(.watermark, minWidth: minWidth) }
        }
    }

    private func toolButton(_ item: Tool, minWidth: CGFloat) -> some View {
        let selected = tool == item
        return Button {
            select(item)
        } label: {
            toolLabel(tr(item.rawValue), symbol: item.symbol, minWidth: minWidth)
                .foregroundStyle(selected ? Color.flatAction : Color.toolInk.opacity(colorScheme == .dark ? 1 : 0.76))
                .background((colorScheme == .dark ? Color.saveFill.opacity(0.45) : Color.actionFill).opacity(selected ? 1 : 0),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityLabel(tr(item.rawValue))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(selected ? tr("收起选项，恢复滚动") : tr("展开选项"))
        .accessibilityIdentifier(item == .frame ? "frameTool" : item == .watermark ? "watermarkTool" : item.rawValue)
    }
}

@MainActor
private func toolLabel(_ title: String, symbol: String?, minWidth: CGFloat = 44) -> some View {
    VStack(spacing: 2.5) {
        if let symbol {
            Image(systemName: symbol)
                .resizable().scaledToFit()
                .fontWeight(.medium)
                .frame(width: 21, height: 21)
        } else {
            WatermarkGlyph()
                .stroke(style: StrokeStyle(lineWidth: 1.65, lineCap: .round, lineJoin: .round))
                .frame(width: 21, height: 21)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(title))
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("watermarkGlyph")
        }
        Text(title).font(.caption.weight(.medium)).fixedSize()
    }
    .padding(.vertical, 6)
    .frame(minWidth: minWidth, maxWidth: .infinity, minHeight: 54)
    .contentShape(Rectangle())
}

// D: a rounded picture outline with three diagonal watermark strokes.
private struct WatermarkGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRoundedRect(in: CGRect(x: 1.65, y: 2.65, width: 17.7, height: 15.7),
                            cornerSize: CGSize(width: 3, height: 3))
        for line in [(5.8, 10.8, 12.1, 7.0), (6.7, 13.7, 14.5, 9.0), (9.1, 15.0, 15.1, 11.4)] {
            path.move(to: CGPoint(x: line.0, y: line.1))
            path.addLine(to: CGPoint(x: line.2, y: line.3))
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 21, y: rect.height / 21)
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
    }
}

private struct FrameOptions: View {
    @Binding var decoration: FrameDecoration?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 5) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    frameGroup(tr("背景"), styles: [nil, .white, .black, .mint])
                    frameGroup(tr("外壳"), styles: [.graphitePhone, .silverPhone])
                        .overlay(alignment: .leading) { Divider().padding(.vertical, 6) }
                }
                .padding(.vertical, 2)
            }
            .defaultScrollAnchor(.center)
            .fixedSize(horizontal: false, vertical: true)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            if decoration != nil {
                frameSegments(tr("边框"), selection: Binding(
                    get: { decoration?.thickness ?? .regular },
                    set: { decoration?.thickness = $0 }
                ), values: FrameDecoration.Thickness.allCases, title: { $0.title })
                .accessibilityIdentifier("frameThickness")
            }
            if decoration?.style.isPhone == true {
                frameSegments(tr("屏幕"), selection: Binding(
                    get: { decoration?.screenStyle ?? .full },
                    set: { decoration?.screen = $0 == .full ? nil : $0 }
                ), values: FrameDecoration.Screen.allCases, title: { $0.title })
                .accessibilityIdentifier("phoneScreenStyle")
            }
        }
    }

    private func frameSegments<Value: Hashable>(_ label: String, selection: Binding<Value>,
                                                values: [Value], title: @escaping (Value) -> String) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.subheadline.weight(.medium)).foregroundStyle(Color.detailInk).fixedSize()
            HStack(spacing: 2) {
                ForEach(values, id: \.self) { value in
                    let selected = selection.wrappedValue == value
                    Button {
                        selection.wrappedValue = value
                    } label: {
                        Text(title(value))
                            .font(.subheadline.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.flatAction : Color.toolInk)
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background {
                                if selected {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Color.controlFill)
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
            .background(colorScheme == .dark ? Color.black.opacity(0.23) : Color(uiColor: .tertiarySystemFill),
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private var miniPage: some View {
        VStack(alignment: .leading, spacing: 2) {
            RoundedRectangle(cornerRadius: 1).fill(Color(red: 0.1, green: 0.55, blue: 0.49)).frame(height: 7)
            Capsule().frame(height: 1.5)
            Capsule().frame(width: 7, height: 1.5)
        }
        .foregroundStyle(.gray)
        .padding(.horizontal, 2)
        .frame(width: 16, height: 26)
        .background(.white, in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.24), lineWidth: 0.7))
        .accessibilityHidden(true)
    }

    private func frameGroup(_ title: String, styles: [FrameDecoration.Style?]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.detailInk)
                .accessibilityAddTraits(.isHeader)
                .fixedSize()
                .padding(.leading, 8)
            HStack(spacing: 0) {
                ForEach(styles, id: \.self) { style in
                    frameButton(style)
                        .containerRelativeFrame(.horizontal) { width, _ in max(48, width / 6) }
                }
            }
        }
    }

    private func frameButton(_ style: FrameDecoration.Style?) -> some View {
        let selected = decoration?.style == style
        return Button {
            if let style {
                decoration = FrameDecoration(style: style, thickness: decoration?.thickness ?? .regular,
                                             screen: style.isPhone ? decoration?.screen : nil)
            } else {
                decoration = nil
            }
        } label: {
            VStack(spacing: 2) {
                let tile = RoundedRectangle(cornerRadius: 8, style: .continuous)
                ZStack {
                    tile.fill(Color.secondary.opacity(0.12))
                    if let style {
                        if style.isPhone {
                            RoundedRectangle(cornerRadius: 7)
                                .fill(Color(cgColor: style.color))
                                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.38)))
                                .frame(width: 24, height: 34)
                            RoundedRectangle(cornerRadius: 5).fill(.black).frame(width: 19, height: 29)
                        } else {
                            tile.fill(Color(cgColor: style.color))
                        }
                        miniPage
                    } else {
                        Image(systemName: "xmark").font(.body).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 40, height: 40)
                .overlay(tile.strokeBorder(selected ? Color.flatAction : Color.secondary.opacity(0.45),
                                           lineWidth: selected ? 2 : 1))
                Text(style?.title ?? tr("无")).font(.caption.weight(selected ? .semibold : .regular)).fixedSize()
            }
            .foregroundStyle(selected ? Color.flatAction : Color.toolInk)
            .frame(minWidth: 44)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("frame-\(style?.rawValue ?? "none")")
    }
}

private struct WatermarkOptions: View {
    @Binding var watermark: Watermark?
    @Environment(\.colorScheme) private var colorScheme
    @Binding var isTextEditing: Bool
    @FocusState private var editingWatermark: Bool

    private var isEditing: Bool { editingWatermark }
    private func endEditing() { editingWatermark = false }

    private var watermarkField: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(spacing: 8) {
            Image(systemName: "textformat")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(tr("输入水印文字"), text: Binding(
                get: { watermark?.text ?? "" },
                set: { watermark?.text = String($0.prefix(80)) }
            ))
            .textFieldStyle(.plain)
            .focused($editingWatermark)
            .submitLabel(.done)
            .onSubmit { endEditing() }
            .autocorrectionDisabled()
            .accessibilityLabel(tr("水印文字"))
            .accessibilityIdentifier("watermarkText")
            if isEditing, watermark?.text.isEmpty == false {
                Button {
                    watermark?.text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("清空水印文字"))
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, isEditing ? 0 : 12)
        .frame(minHeight: 44)
        .background(colorScheme == .dark ? Color.controlFill : Color(uiColor: .tertiarySystemFill), in: shape)
        .overlay(shape.strokeBorder(isEditing ? Color.flatAction : Color.secondary.opacity(0.2)))
    }

    private func inkButton(_ ink: Watermark.Ink) -> some View {
        let selected = watermark?.customColor == nil && watermark?.ink == ink
        return Button {
            watermark?.select(ink)
            endEditing()
        } label: {
            Circle().fill(Color(uiColor: ink.color))
                .overlay(Circle().strokeBorder(Color.secondary.opacity(0.4)))
                .frame(width: 26, height: 26)
                .overlay {
                    if selected {
                        Image(systemName: "checkmark").font(.caption.bold())
                            .foregroundStyle(ink == .white || ink == .mint ? Color.black : .white)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ink.title)
        .accessibilityIdentifier("watermarkColor-" + ink.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var watermarkColors: some View {
        HStack(spacing: 0) {
            inkButton(.teal)
            inkButton(.white)
            inkButton(.black)
            inkButton(.mint)
            inkButton(.red)
            ColorPicker(tr("自定义水印颜色"), selection: Binding<CGColor>(
                get: { (watermark?.textColor ?? Watermark.Ink.teal.color).cgColor },
                set: { if let rgb = Watermark.RGB($0) { watermark?.customColor = rgb } }
            ), supportsOpacity: false)
            .labelsHidden()
            .frame(width: 44, height: 44)
            .accessibilityIdentifier("watermarkCustomColor")
            .simultaneousGesture(TapGesture().onEnded { endEditing() }, including: isEditing ? .all : .subviews)
            .accessibilityAddTraits(watermark?.customColor == nil ? [] : .isSelected)
        }
    }

    private var watermarkPosition: some View {
        Picker(tr("位置"), selection: Binding(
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

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(tr("添加水印"))
                    .font(.subheadline.weight(.semibold))
                    .onTapGesture {
                        if isEditing { endEditing() }
                        else { watermark = watermark == nil ? Watermark() : nil }
                    }
                    .accessibilityHidden(true)
                Spacer(minLength: 4)
                if isEditing {
                    Text("\(watermark?.text.count ?? 0) / 80")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Button(tr("完成")) { endEditing() }
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("finishWatermark")
                }
                Toggle(tr("添加水印"), isOn: Binding(
                    get: { watermark != nil },
                    set: { watermark = $0 ? (watermark ?? Watermark()) : nil }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel(tr("添加水印"))
                .accessibilityIdentifier("watermarkEnabled")
            }
            if watermark != nil {
                watermarkField
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) {
                        watermarkColors
                        Spacer(minLength: 0)
                            .contentShape(Rectangle())
                            .onTapGesture { endEditing() }
                        if !isEditing { watermarkPosition.fixedSize() }
                    }
                    VStack(spacing: 0) {
                        watermarkColors
                        if !isEditing { watermarkPosition }
                    }
                }
                if !isEditing {
                    HStack {
                        Text(tr("大小")).font(.caption)
                        Slider(value: Binding(
                            get: { watermark?.size ?? 0.04 },
                            set: { watermark?.size = $0 }
                        ), in: 0.02...0.10, step: 0.005)
                        .accessibilityLabel(tr("水印大小"))
                        Text(tr("透明度")).font(.caption)
                        Slider(value: Binding(
                            get: { watermark?.opacity ?? 0.65 },
                            set: { watermark?.opacity = $0 }
                        ), in: 0.15...1, step: 0.05)
                        .accessibilityLabel(tr("水印透明度"))
                    }
                }
            }
        }
        .onChange(of: editingWatermark) { _, focused in
            isTextEditing = focused
        }
        .onChange(of: isTextEditing) { _, focused in
            if !focused { endEditing() }
        }
        .onChange(of: watermark != nil) { _, enabled in
            if !enabled { endEditing() }
        }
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
