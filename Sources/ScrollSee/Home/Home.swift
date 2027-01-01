import PhotosUI
import SwiftUI
import UserNotifications

struct Home: View {
    @ObservedObject var notifications: CaptureNotifications
    @Binding var appearance: AppAppearance
    @AppStorage(AppLanguage.key, store: AppLanguage.defaults) private var language: AppLanguage = .system
    private enum Page: Hashable { case settings, tutorial, web, editor }
    @State private var pages: [Page] = []
    private var settings: Bool { pages.last == .settings }
    private var tutorial: Bool { pages.last == .tutorial }
    private var showWeb: Bool { pages.last == .web }
    @Environment(\.scenePhase) private var phase
    @State private var selection = [PhotosPickerItem]()
    @State private var pendingPhotos = [Data]()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var chooseDirection: Bool { !pendingPhotos.isEmpty }
    @State private var video: PhotosPickerItem?
    @State private var folders = [URL]()
    @State private var recent = [Recent]()
    @State private var current: Recent?
    @State private var openedAutomatically = false
    @State private var revealedRow: URL?
    @State private var deleting: Recent?
    @State private var loading = false
    @State private var exporting = false
    private struct OriginalShare: Identifiable {
        let url: URL
        var id: URL { url }
    }
    @State private var originalShare: OriginalShare?
    @State private var originalShareFolder: URL?
    @State private var error: String?
    @State private var showNotificationButton = false
    @State private var recording = false
    @State private var shareGuide = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sharedWebURL: URL?
    @AppStorage("lastOpenedRecording") private var lastOpenedRecording = 0.0

    var body: some View {
        NavigationStack(path: $pages) {
            List {
                Group {
                    VStack(alignment: .leading, spacing: 20) {
                        homeHeader
                        CaptureCard(recording: recording)
                            .onChange(of: recording) {
                                if recording {
                                    UIAccessibility.post(notification: .announcement,
                                        argument: tr("录制已开始，请切换到要截图的 App，缓慢向上滑动。"))
                                }
                            }
                        Text(tr("截图工具")).font(.headline).padding(.bottom, -8)
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 10) {
                            Button { pages = [.web] } label: {
                                row("globe", tr("网页截图"), tr("输入网址或从浏览器分享"))
                            }.accessibilityIdentifier("webCapture")
                            PhotosPicker(
                                selection: $selection, maxSelectionCount: 12, selectionBehavior: .ordered,
                                matching: .images
                            ) {
                                row("photo.stack", tr("拼接截图"), tr("上下去重或左右拼接，最多 12 张"))
                            }
                            PhotosPicker(selection: $video, matching: .videos) {
                                row("play.rectangle", tr("录屏转长图"), tr("从相册选择录屏，自动拼接成长截图"))
                            }
                        }.buttonStyle(HomePressStyle())
                        if !recent.isEmpty {
                            Text(tr("最近截图")).font(.headline)
                        }
                    }
                    .buttonStyle(.borderless)
                    .listRowInsets(EdgeInsets(top: 14, leading: 20, bottom: recent.isEmpty ? 0 : 12, trailing: 20))
                    ForEach(recent) { item in
                        RecentRow(item: item, revealed: $revealedRow) { open(item) } delete: { deleting = item } export: { exportOriginals(item) }
                            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 10, trailing: 20))
                    }
                    VStack(spacing: 4) {
                        Group {
                            if typeSize > .xLarge {
                                VStack(spacing: 0) {
                                    controlCenterHelp
                                    webShareHelp
                                }
                            } else {
                                HStack(spacing: 12) {
                                    controlCenterHelp
                                    Divider().frame(height: 16)
                                    webShareHelp
                                }
                            }
                        }
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.actionInk)
                        .buttonStyle(HomePressStyle())
                        Label(tr("仅在本机处理，不录制声音"), systemImage: "lock.shield")
                            .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }
                    .listRowInsets(EdgeInsets(top: recent.isEmpty ? 14 : 4, leading: 20, bottom: 24, trailing: 20))
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .id(language)
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .listRowSpacing(0)
            .background(Color.page)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .settings:
                    SettingsView(language: $language, appearance: $appearance)
                case .tutorial:
                    Tutorial { pages = [] }
                        .toolbar(.hidden, for: .navigationBar)
                        .nativePageBack()
                case .web:
                    WebCapture(initialURL: sharedWebURL) { item in
                        // Replace the web page with its result, preserving the
                        // existing behavior: closing the preview returns home.
                        open(item)
                    }
                case .editor:
                    if let current {
                        Editor(item: current, newRecording: openedAutomatically)
                    }
                }
            }
            .disabled(loading)
            .overlay {
                if loading {
                    ProgressView(tr(exporting ? "正在导出原始素材" : "正在导入")).padding().background(
                        .regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .blur(radius: chooseDirection ? 3 : 0)
        .allowsHitTesting(!chooseDirection)
        .accessibilityHidden(chooseDirection)
        .overlay {
            if chooseDirection {
                ZStack {
                    Color.black.opacity(0.46).ignoresSafeArea()
                        .onTapGesture { pendingPhotos = [] }
                        .transition(.opacity)
                        .accessibilityHidden(true)
                    JoinPicker { direction in
                        let photos = pendingPhotos
                        pendingPhotos = []
                        if let direction { load { .photos(photos, direction: direction) } }
                    }
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
                }
                .edgeSwipeClose { pendingPhotos = [] }
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: chooseDirection)
        .tint(.flatAction)
        #if DEBUG && targetEnvironment(simulator)
        .task {
            let arguments = ProcessInfo.processInfo.arguments
            let joinFixture = arguments.contains("-joinFixture")
            let fromRecents = joinFixture || arguments.contains("-recentFixture")
            guard fromRecents || arguments.contains("-toolbarFixture") else { return }
            let source: Source
            if joinFixture {
                // Distinct synthetic frames exercise the horizontal seam editor.
                let size = CGSize(width: 360, height: 780)
                let images = [UIColor.red, UIColor.blue].map { ink in
                    UIGraphicsImageRenderer(size: size).pngData { canvas in
                        UIColor.white.setFill()
                        canvas.fill(CGRect(origin: .zero, size: size))
                        ink.setFill()
                        for y in stride(from: 24, to: 740, by: 70) {
                            canvas.fill(CGRect(x: 30, y: y, width: 300, height: 32))
                        }
                    }
                }
                source = .photos(images, direction: .horizontal)
                if arguments.contains("-directionFixture") { pendingPhotos = images }
            } else {
                let size = CGSize(width: 360, height: 1800)
                let data = UIGraphicsImageRenderer(size: size).pngData { canvas in
                    UIColor.black.setFill()
                    canvas.fill(CGRect(origin: .zero, size: size))
                }
                source = .webPage(data)
            }
            if let item = try? await Recent.store(source, in: FileManager.default.temporaryDirectory) {
                if fromRecents {
                    recent = [item]
                } else {
                    open(item)
                }
            }
        }
        #endif
        .task { Inbox.removeAbandonedCaptures() }
        .task(id: phase) {
            guard phase == .active else { return }
            await checkNotifications()
            // A notification tap may reach the delegate just after activation.
            try? await Task.sleep(for: .milliseconds(250))
            while !Task.isCancelled {
                if current == nil && !loading && originalShare == nil && !tutorial && !settings && !shareGuide && !showWeb && !chooseDirection {
                    refresh()
                }
                // The extension can finish after Home becomes active, even without notification permission.
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onChange(of: notifications.requestedCapture) {
            if phase == .active, !settings, notifications.requestedCapture != nil { refresh() }
        }
        .onChange(of: pages) { old, new in
            if old.contains(.web), !new.contains(.web) { sharedWebURL = nil }
            if old.contains(.editor), !new.contains(.editor) {
                current = nil
                folders = []
            }
            if new.isEmpty { refresh() }
        }
        .sheet(item: $originalShare, onDismiss: {
            if let folder = originalShareFolder { try? FileManager.default.removeItem(at: folder) }
            originalShareFolder = nil
            refresh()
        }) { item in
            ShareSheet(file: item.url)
        }
        .sheet(isPresented: $shareGuide, onDismiss: refresh) {
            WebShareGuide()
        }
        .onChange(of: selection) {
            if !selection.isEmpty { importPhotos() }
        }
        .onChange(of: video) {
            guard let video else { return }
            load {
                guard let movie = try await video.loadTransferable(type: Movie.self) else {
                    throw StitchError.unreadable
                }
                return .movie(movie.url)
            }
        }
        .alert(tr("删除这张截图？"), isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { item in
            Button(tr("删除"), role: .destructive) {
                do {
                    try item.delete()
                    clearNotices(for: item)
                    refresh()
                } catch { self.error = error.localizedDescription }
            }
            Button(tr("取消"), role: .cancel) {}
        } message: { _ in
            Text(tr("本机素材和编辑记录将永久删除。相册里的原图、视频和已保存图片不受影响。"))
        }
        .alert(tr("提示"), isPresented: Binding(get: { error != nil }, set: { _ in error = nil })) {
            Button(tr("好")) {}
        } message: {
            Text(error ?? "")
        }
    }

    private var homeHeader: some View {
        ViewThatFits(in: .horizontal) {
            headerRow(.largeTitle)
            headerRow(.title2)
            VStack(alignment: .leading, spacing: 12) {
                homeTitle(.largeTitle)
                ViewThatFits(in: .horizontal) {
                    headerActions
                    VStack(alignment: .trailing, spacing: 8) {
                        tutorialAction
                        notificationAction
                        settingsAction
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func headerRow(_ style: Font.TextStyle) -> some View {
        HStack(spacing: 8) {
            homeTitle(style).fixedSize()
            Spacer(minLength: 0)
            headerActions
        }
    }

    private func homeTitle(_ style: Font.TextStyle) -> some View {
        HStack(spacing: 8) {
            Image(decorative: "HomeLogo")
                .resizable()
                .frame(width: 32, height: 32)
            Text("ScrollSee")
                .font(.system(style, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
    }

    private var headerActions: some View {
        HStack(spacing: 8) {
            tutorialAction
            notificationAction
            settingsAction
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var tutorialAction: some View {
        Button {
            pages = [.tutorial]
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "questionmark.circle").font(.title3)
                Text(tr("教程")).font(.subheadline.weight(.semibold))
            }
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .actionSurface(Capsule())
            .contentShape(Capsule())
        }
        .accessibilityLabel(tr("使用教程"))
    }

    @ViewBuilder
    private var notificationAction: some View {
        if showNotificationButton {
            Button {
                Task { await checkNotifications(fromButton: true) }
            } label: {
                Label(tr("通知"), systemImage: "bell.badge").font(.subheadline.weight(.semibold))
                    .fixedSize().padding(.horizontal, 8)
                    .frame(minHeight: 44).actionSurface(Capsule())
            }
            .accessibilityLabel(tr("开启完成通知"))
        }
    }

    private var settingsAction: some View {
        Button { pages = [.settings] } label: {
            Image(systemName: "gearshape")
                .font(.headline)
                .frame(width: 44, height: 44)
                .actionSurface(Circle())
        }
        .accessibilityLabel(tr("设置"))
        .accessibilityIdentifier("settings")
    }

    private var controlCenterHelp: some View {
        Button { pages = [.tutorial] } label: {
            Label(tr("控制中心教程"), systemImage: "record.circle")
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("controlCenterTutorial")
    }

    private var webShareHelp: some View {
        Button { shareGuide = true } label: {
            Label(tr("网页分享教程"), systemImage: "square.and.arrow.up")
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("webShareTutorial")
    }

    nonisolated private func row(_ icon: String, _ title: String, _ caption: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3.weight(.medium)).frame(width: 44, height: 44)
                .foregroundStyle(Color.iconInk).background(
                    Color.iconFill, in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Color.primary)
                Text(caption).font(.subheadline).foregroundStyle(Color.primary.opacity(0.78))
            }.multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.right").font(.body.bold()).foregroundStyle(Color.chevronInk)
        }.padding().entrySurface().contentShape(Rectangle())
    }

    private func importPhotos() {
        let items = selection
        load(choose: true) {
            var data = [Data]()
            for item in items {
                guard let bytes = try await item.loadTransferable(type: Data.self) else {
                    throw StitchError.unreadable
                }
                data.append(bytes)
            }
            return .photos(data)
        }
    }

    private func load(choose: Bool = false, _ action: @escaping @MainActor () async throws -> Source) {
        loading = true
        Task {
            defer {
                selection = []
                video = nil
                loading = false
            }
            do {
                let input = try await action()
                if choose, case .photos(let data, _) = input, data.count > 1 {
                    pendingPhotos = data
                } else {
                    defer {
                        if case .movie(let temporary) = input { try? FileManager.default.removeItem(at: temporary) }
                    }
                    open(try await Recent.store(input))
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func exportOriginals(_ item: Recent) {
        guard !loading, originalShare == nil, originalShareFolder == nil else { return }
        revealedRow = nil
        loading = true
        exporting = true
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        Task {
            defer { loading = false; exporting = false }
            do {
                let url = try await item.exportOriginals(to: folder)
                originalShareFolder = folder
                originalShare = OriginalShare(url: url)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                self.error = error.localizedDescription
            }
        }
    }

    private func clearNotices(for item: Recent) {
        guard case .recording = item.state.kind else { return }
        let id = item.id.deletingPathExtension().lastPathComponent + ".pending"
        let ids = [id, id + ".finished"]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    private func open(_ item: Recent, automatically: Bool = false) {
        if case .recording = item.state.kind {
            lastOpenedRecording = max(lastOpenedRecording, item.state.created.timeIntervalSince1970)
            Inbox.markOpened(item.id)
            // Returning to the app can race a scheduled end-of-broadcast alert.
            clearNotices(for: item)
        }
        openedAutomatically = automatically
        current = item
        pages = [.editor]
    }

    private func openNotificationSettings() async {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            await UIApplication.shared.open(url)
        }
    }

    private func checkNotifications(fromButton: Bool = false) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        #if DEBUG
        if let root = Inbox.root {
            let delivered = await center.deliveredNotifications()
            let pending = await center.pendingNotificationRequests()
            let summary = """
            authorized=\(settings.authorizationStatus == .authorized)
            alerts=\(settings.alertSetting == .enabled)
            banners=\(settings.alertStyle != .none)
            center=\(settings.notificationCenterSetting == .enabled)
            summary=\(settings.scheduledDeliverySetting == .enabled)
            sound=\(settings.soundSetting == .enabled)
            delivered=\(delivered.count), pending=\(pending.count)
            afterStop=\(delivered.contains { $0.request.identifier.hasSuffix(".finished") })
            duringCapture=\(delivered.contains { $0.request.identifier.hasSuffix(".pending") })
            """
            try? summary.write(to: root.appendingPathComponent("notice-status.txt"), atomically: true, encoding: .utf8)
        }
        #endif
        guard !Task.isCancelled else { return }
        var status = settings.authorizationStatus
        #if DEBUG && targetEnvironment(simulator)
        switch UserDefaults.standard.string(forKey: "notificationStatusForUITests") {
        case "authorized": status = .authorized
        case "denied": status = .denied
        default: break
        }
        #endif
        if status == .notDetermined {
            let granted = try? await center.requestAuthorization(options: [.alert])
            guard !Task.isCancelled else { return }
            showNotificationButton = granted != true
        } else {
            showNotificationButton = status == .denied
            if fromButton && showNotificationButton { await openNotificationSettings() }
        }
    }

    private func refresh() {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-recentFixture") || ProcessInfo.processInfo.arguments.contains("-joinFixture") {
            recent = recent.compactMap { try? Recent.read($0.id) }
            return
        }
        #endif
        // The extension creates its pending directory only after the system countdown.
        // Ignore old directories left behind by interrupted broadcasts.
        let started = Inbox.sessions("pending").compactMap {
            Double($0.deletingPathExtension().lastPathComponent)
        }.max()
        recording = started.map { (0..<30).contains(Date().timeIntervalSince1970 - $0) } ?? false
        let ready = Inbox.sessions("ready")
        let urls = ready + Recent.folders()
        if folders != urls {
            folders = urls
            recent = urls.compactMap { try? Recent.read($0) }.sorted { $0.state.created > $1.state.created }
        }
        guard !settings, !tutorial, !shareGuide, !showWeb, !loading, originalShare == nil, !chooseDirection, deleting == nil else { return }
        if let id = notifications.requestedCapture {
            let requested = recent.first { $0.id.deletingPathExtension().lastPathComponent + ".pending" == id }
            if let current {
                if current.id == requested?.id { notifications.requestedCapture = nil }
                return
            }
            if requested == nil, Inbox.sessions("pending").contains(where: { $0.lastPathComponent == id }) {
                return
            }
            notifications.requestedCapture = nil
            if let requested {
                open(requested)
                return
            }
        }
        if phase == .active, !recording, current == nil, error == nil,
           let root = Inbox.root, let url = WebLinkInbox.take(in: root) {
            sharedWebURL = url
            pages = [.web]
            return
        }
        if !recording, current == nil,
            let newest = recent.first(where: { $0.id.pathExtension == "ready" }),
            newest.state.created.timeIntervalSince1970 > lastOpenedRecording
        {
            open(newest, automatically: true)
        }
    }
}

private struct RecentRow: View {
    let item: Recent
    @Binding var revealed: URL?
    let open: () -> Void
    let delete: () -> Void
    let export: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrollX: CGFloat = 0
    private let buttonWidth: CGFloat = 78
    private let spacing: CGFloat = 10

    private var travel: CGFloat { buttonWidth + spacing }
    private var inset: CGFloat { min(travel, max(0, -scrollX)) }

    // Use the native scroll spring for the whole row, including the button.
    // Limit the excursion to less than the 20-point page margin.
    private var rowOffset: CGFloat {
        guard !reduceMotion else { return 0 }
        let excess = scrollX + inset
        return 18 * excess / (18 + abs(excess))
    }

    private struct Snap: ScrollTargetBehavior {
        func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
            let travel = context.contentSize.width - context.containerSize.width
            target.rect.origin.x = target.rect.minX > travel / 2 ? travel : 0
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: spacing) {
                    entry
                        // Cancel the card's own overshoot before moving the entire row.
                        .offset(x: -scrollX - inset)
                        .padding(.leading, inset)
                        .containerRelativeFrame(.horizontal)
                        .id(item.id)
                        .background {
                            GeometryReader { geometry in
                                let offset = geometry.frame(in: .scrollView(axis: .horizontal)).minX
                                Color.clear.onChange(of: offset) { previous, position in
                                    scrollX = position
                                    if inset > travel / 2 && -previous <= travel / 2 {
                                        revealed = item.id
                                    } else if inset <= travel / 2 && revealed == item.id {
                                        revealed = nil
                                    }
                                }
                            }
                        }
                    Color.clear.frame(width: buttonWidth).accessibilityHidden(true)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(Snap())
            // Keep taps outside the decelerating scroll view. The visible
            // action and its hit area share one offset throughout the swipe.
            .overlay(alignment: .trailing) {
                if inset > spacing {
                    deleteButton
                        .offset(x: travel - inset)
                }
            }
            .clipped()
            .offset(x: rowOffset)
            .onChange(of: revealed) { old, new in
                // A right swipe already has a native snap target. Only drive the
                // scroll position when a tap or a different row closes this one.
                if old == item.id && new != item.id && inset > travel / 2 {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        proxy.scrollTo(item.id, anchor: .leading)
                    }
                }
            }
        }
    }

    private var deleteButton: some View {
        let progress = (inset - spacing) / buttonWidth
        return Button(role: .destructive, action: confirmDeletion) {
            Text(tr("删除")).font(.headline).foregroundStyle(.white)
                .frame(width: buttonWidth).frame(maxHeight: .infinity)
                .background(Color(red: 0.8, green: 0.15, blue: 0.17), in: entryShape)
                .scaleEffect(reduceMotion ? 1 : 0.92 + 0.08 * progress, anchor: .leading)
                .opacity(reduceMotion ? 1 : 0.65 + 0.35 * progress)
                .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .accessibilityIdentifier("removeCapture")
    }

    private func confirmDeletion() {
        revealed = nil
        delete()
    }

    @ViewBuilder
    private var saveStatus: some View {
        switch item.state.status {
        case .draft:
            HStack(spacing: 6) {
                Circle().frame(width: 6, height: 6).accessibilityHidden(true)
                Text(tr("未保存 · 点击继续"))
            }
            .foregroundStyle(Color.draftInk)
        case .edited:
            Text(tr("已编辑，待保存")).foregroundStyle(Color.lagoon)
        case .saved:
            Text(tr("已保存")).foregroundStyle(Color.savedInk)
        }
    }

    private var entry: some View {
        Button {
            if revealed != nil { revealed = nil } else { open() }
        } label: {
            HStack(spacing: 12) {
                Color.page.frame(width: 48, height: 60)
                    .overlay {
                        if let data = item.state.thumbnail, let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFit()
                        } else {
                            Image(systemName: "photo.stack").foregroundStyle(Color.lagoon)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.state.created, format: .dateTime.year().month(.twoDigits).day().hour().minute())
                        .font(.subheadline.weight(.semibold))
                        .minimumScaleFactor(0.85)
                    saveStatus.font(.footnote.weight(.medium))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.body.bold()).foregroundStyle(Color.chevronInk)
            }
            .multilineTextAlignment(.leading)
            .padding(12).entrySurface().contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .contextMenu {
            Button(action: export) { Label(tr("导出原始素材"), systemImage: "square.and.arrow.up") }
        }
        .accessibilityAction(named: tr("导出原始素材"), export)
        .accessibilityIdentifier("recentCapture")
        .accessibilityAction(named: tr("删除"), confirmDeletion)
    }
}

private struct HomePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brightness(configuration.isPressed ? -0.14 : 0)
    }
}

private var entryShape: RoundedRectangle { RoundedRectangle(cornerRadius: 18) }

private extension View {
    func actionSurface<S: InsettableShape>(_ shape: S) -> some View {
        foregroundStyle(Color.actionInk)
            .background(Color.actionFill, in: shape)
            .overlay(shape.strokeBorder(Color.actionEdge))
            .contentShape(shape)
    }

    nonisolated func entrySurface() -> some View {
        let shape = entryShape
        return background(Color.panel, in: shape)
            .overlay(shape.strokeBorder(Color.cardEdge))
    }
}
