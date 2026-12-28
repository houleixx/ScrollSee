import PhotosUI
import SwiftUI
import UserNotifications

struct Home: View {
    @ObservedObject var notifications: CaptureNotifications
    @Environment(\.scenePhase) private var phase
    @State private var selection = [PhotosPickerItem]()
    @State private var pendingPhotos = [Data]()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var chooseDirection: Bool { !pendingPhotos.isEmpty }
    @State private var video: PhotosPickerItem?
    @State private var folders = [URL]()
    @State private var recent = [Recent]()
    @State private var current: Recent?
    @State private var deleting: Recent?
    @State private var loading = false
    @State private var error: String?
    @State private var notified = false
    @State private var testingNotice = false
    @State private var recording = false
    @State private var tutorial = false
    @AppStorage("lastOpenedRecording") private var lastOpenedRecording = 0.0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 8) {
                        Text("ScrollSee").font(.system(.largeTitle, design: .rounded, weight: .bold))
                            .lineLimit(1).minimumScaleFactor(0.65)
                        Spacer(minLength: 0)
                        Button {
                            tutorial = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "questionmark.circle").font(.title3)
                                Text("教程").font(.subheadline.weight(.semibold))
                            }
                            .fixedSize()
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .actionSurface(Capsule())
                            .contentShape(Capsule())
                        }.accessibilityLabel("使用教程")
                        if notified {
                            Menu {
                                Button("发送测试通知（5 秒后）", systemImage: "bell") {
                                    Task { await testNotice() }
                                }
                                .disabled(testingNotice)
                                Button("系统通知设置", systemImage: "gearshape") {
                                    Task { await openNotificationSettings() }
                                }
                            } label: {
                                Image(systemName: "bell").font(.headline)
                                    .frame(width: 44, height: 44).actionSurface(Circle())
                            }.accessibilityLabel("通知")
                        } else {
                            Button {
                                Task { await checkNotifications(fromButton: true) }
                            } label: {
                                Label("通知", systemImage: "bell.badge").font(.subheadline.weight(.semibold))
                                    .fixedSize().padding(.horizontal, 8)
                                    .frame(minHeight: 44).actionSurface(Capsule())
                            }.accessibilityLabel("开启完成通知")
                        }
                    }
                    if testingNotice {
                        Text("测试通知将在 5 秒后发出，请切换到其他 App 查看横幅。")
                            .font(.subheadline).foregroundStyle(Color.lagoon)
                    }
                    CaptureCard(recording: recording)
                        .onChange(of: recording) {
                            if recording {
                                UIAccessibility.post(notification: .announcement,
                                    argument: "录制已开始，请切换到要截图的 App，缓慢向上滑动。")
                            }
                        }
                    Text("从相册导入").font(.headline).padding(.bottom, -8)
                    VStack(spacing: 10) {
                        PhotosPicker(
                            selection: $selection, maxSelectionCount: 12, selectionBehavior: .ordered,
                            matching: .images
                        ) {
                            row("photo.stack", "拼接截图", "上下去重或左右拼接，最多 12 张")
                        }
                        PhotosPicker(selection: $video, matching: .videos) {
                            row("play.rectangle", "导入录屏", "选择 60 秒以内的竖屏视频")
                        }
                    }.buttonStyle(ActionStyle())
                    if !recent.isEmpty {
                        Text("最近截图").font(.headline).padding(.bottom, -8)
                        LazyVStack(spacing: 10) {
                            ForEach(recent) { item in
                                RecentRow(item: item) { open(item) } delete: { deleting = item }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 15) {
                        Text("从控制中心开始").font(.headline)
                        step(1, "长按屏幕录制，选择 ScrollSee。")
                        step(2, "开始直播，在目标页面缓慢向上滑动。")
                        step(3, "点红色标记结束录屏，再点通知看长图。")
                    }.padding(.vertical, 4)
                    Label("仅在本机处理，不录制声音", systemImage: "lock.shield")
                        .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }.padding(.horizontal, 20).padding(.vertical, 14)
            }
            .background(Color.page)
            .toolbar(.hidden, for: .navigationBar)
            .disabled(loading)
            .overlay {
                if loading {
                    ProgressView("正在导入").padding().background(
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
                    JoinPicker(inputs: pendingPhotos) { direction in
                        let photos = pendingPhotos
                        pendingPhotos = []
                        if let direction { load { .photos(photos, direction: direction) } }
                    }
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
                }
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: chooseDirection)
        .tint(.lagoon)
        .task { Inbox.removeAbandonedCaptures() }
        .task(id: phase) {
            guard phase == .active else { return }
            await checkNotifications()
            // A notification tap may reach the delegate just after activation.
            try? await Task.sleep(for: .milliseconds(250))
            while !Task.isCancelled {
                if current == nil && !loading && !tutorial && !chooseDirection {
                    refresh()
                }
                // The extension can finish after Home becomes active, even without notification permission.
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onChange(of: notifications.requestedCapture) {
            if phase == .active, notifications.requestedCapture != nil { refresh() }
        }
        .fullScreenCover(isPresented: $tutorial, onDismiss: refresh) {
            Tutorial { tutorial = false }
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
        .fullScreenCover(item: $current, onDismiss: {
            folders = []
            refresh()
        }) { item in
            Editor(item: item)
        }
        .alert("删除这张截图？", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { item in
            Button("删除", role: .destructive) {
                do {
                    try item.delete()
                    clearNotices(for: item)
                    refresh()
                } catch { self.error = error.localizedDescription }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("本机素材和编辑记录将永久删除。相册里的原图、视频和已保存图片不受影响。")
        }
        .alert("提示", isPresented: Binding(get: { error != nil }, set: { _ in error = nil })) {
            Button("好") {}
        } message: {
            Text(error ?? "")
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(String(number)).font(.footnote.bold()).foregroundStyle(Color.lagoon)
                .frame(width: 25, height: 25).background(Color.lagoon.opacity(0.11), in: Circle())
            Text(text).font(.subheadline).foregroundStyle(Color.primary.opacity(0.74))
        }
    }

    nonisolated private func row(_ icon: String, _ title: String, _ caption: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3.weight(.medium)).frame(width: 44, height: 44)
                .foregroundStyle(Color.onLagoon).background(
                    Color.lagoon, in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Color.primary)
                Text(caption).font(.subheadline).foregroundStyle(Color.primary.opacity(0.78))
            }.multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.right").font(.body.bold()).foregroundStyle(Color.actionInk)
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
            if !automatically { clearNotices(for: item) }
        }
        current = item
    }

    private func openNotificationSettings() async {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            await UIApplication.shared.open(url)
        }
    }

    private func testNotice() async {
        guard !testingNotice else { return }
        testingNotice = true
        defer { testingNotice = false }
        let content = UNMutableNotificationContent()
        content.title = "ScrollSee 通知测试"
        content.body = "这是一条测试通知，无需录屏。"
        content.interruptionLevel = .active
        let request = UNNotificationRequest(
            identifier: "notice-test", content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))
        do {
            try await UNUserNotificationCenter.current().add(request)
            try? await Task.sleep(for: .seconds(5))
        } catch { self.error = error.localizedDescription }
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
            test=\(delivered.contains { $0.request.identifier == "notice-test" })
            """
            try? summary.write(to: root.appendingPathComponent("notice-status.txt"), atomically: true, encoding: .utf8)
        }
        #endif
        if settings.authorizationStatus == .notDetermined {
            notified = (try? await center.requestAuthorization(options: [.alert])) == true
        } else {
            notified = settings.authorizationStatus == .authorized && settings.alertSetting == .enabled
                && settings.alertStyle != .none
            if fromButton && !notified { await openNotificationSettings() }
        }
    }

    private func refresh() {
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
        guard !tutorial, !loading, !chooseDirection, deleting == nil else { return }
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
    let open: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: open) {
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
                        Text(item.state.created.formatted(date: .numeric, time: .shortened))
                            .font(.subheadline.weight(.semibold))
                        Text(item.state.status).font(.footnote).foregroundStyle(Color.lagoon)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.body.bold()).foregroundStyle(Color.actionInk)
                }
                .multilineTextAlignment(.leading).contentShape(Rectangle())
            }.buttonStyle(ActionStyle())
            Button(role: .destructive, action: delete) {
                Image(systemName: "trash").frame(width: 44, height: 44)
                    .foregroundStyle(Color(uiColor: .systemRed))
                    .background(Color.red.opacity(0.1), in: Circle())
                    .overlay(Circle().strokeBorder(Color.red.opacity(0.7)))
            }.accessibilityLabel("删除截图")
        }
        .padding(12).entrySurface()
    }
}

private extension View {
    nonisolated func entrySurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: 18)
        return background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay(shape.strokeBorder(Color.actionInk.opacity(0.58)))
    }
}
