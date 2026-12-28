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
    @State private var sessions = [URL]()
    @State private var source: Source?
    @State private var showing = false
    @State private var loading = false
    @State private var error: String?
    @State private var notified = false
    @State private var recording = false
    @State private var tutorial = false
    @State private var seen = Set<URL>()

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
                            .background(.background, in: Capsule())
                            .contentShape(Capsule())
                        }.accessibilityLabel("使用教程")
                        if !notified {
                            Button {
                                Task { await checkNotifications(fromButton: true) }
                            } label: {
                                Label("通知", systemImage: "bell.badge").font(.subheadline.weight(.semibold))
                                    .fixedSize().padding(.horizontal, 8)
                                    .frame(minHeight: 44).background(.background, in: Capsule())
                            }.accessibilityLabel("开启完成通知")
                        }
                    }
                    CaptureCard(recording: recording)
                        .onChange(of: recording) {
                            if recording {
                                UIAccessibility.post(notification: .announcement,
                                    argument: "录制已开始，请切换到要截图的 App，缓慢向上滑动。")
                            }
                        }
                    Text("从相册导入").font(.headline).padding(.bottom, -8)
                    VStack(spacing: 0) {
                        PhotosPicker(
                            selection: $selection, maxSelectionCount: 12, selectionBehavior: .ordered,
                            matching: .images
                        ) {
                            row("photo.stack", "拼接截图", "上下去重或左右拼接，最多 12 张")
                        }
                        Divider().padding(.leading, 74)
                        PhotosPicker(selection: $video, matching: .videos) {
                            row("play.rectangle", "导入录屏", "选择 60 秒以内的竖屏视频")
                        }
                    }.background(.background, in: RoundedRectangle(cornerRadius: 22))
                    if !sessions.isEmpty {
                        Text("待处理录制").font(.headline)
                        ForEach(sessions, id: \.self) { url in
                            HStack {
                                Button(
                                    "打开录制 · "
                                        + Date(
                                            timeIntervalSince1970: Double(
                                                url.deletingPathExtension().lastPathComponent) ?? 0
                                        ).formatted()
                                ) {
                                    open(.recording(url))
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    Source.recording(url).discard()
                                    refresh()
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 15) {
                        Text("从控制中心开始").font(.headline)
                        step(1, "长按屏幕录制，选择 ScrollSee。")
                        step(2, "开始直播，在目标页面缓慢向上滑动。")
                        step(3, "点通知看长图，点红色标记结束录屏。")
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
                        if let direction { open(.photos(photos, direction: direction)) }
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
                if !showing && !loading && !tutorial && !chooseDirection {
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
        .fullScreenCover(
            isPresented: $showing,
            onDismiss: {
                source?.discard()
                source = nil
                refresh()
            }
        ) { if let source { Editor(source: source) } }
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
                .foregroundStyle(Color.lagoon).background(
                    Color.lagoon.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Color.primary)
                Text(caption).font(.subheadline).foregroundStyle(Color.primary.opacity(0.65))
            }.multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.secondary)
        }.padding().contentShape(Rectangle())
    }

    private func importPhotos() {
        let items = selection
        load {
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

    private func load(_ action: @escaping @MainActor () async throws -> Source) {
        loading = true
        Task {
            defer {
                selection = []
                video = nil
                loading = false
            }
            do {
                let input = try await action()
                if case .photos(let data, _) = input, data.count > 1 {
                    pendingPhotos = data
                } else {
                    open(input)
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func open(_ input: Source) {
        if case .recording(let url) = input {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [
                url.deletingPathExtension().lastPathComponent + ".pending"
            ])
        }
        source = input
        showing = true
    }

    private func checkNotifications(fromButton: Bool = false) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            notified = (try? await center.requestAuthorization(options: [.alert])) == true
        } else {
            notified = settings.authorizationStatus == .authorized && settings.alertSetting == .enabled
                && settings.alertStyle != .none
            if fromButton && !notified, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                await UIApplication.shared.open(url)
            }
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
        if ready != sessions { sessions = ready }
        guard !tutorial, !loading, !chooseDirection else { return }
        if let id = notifications.requestedCapture {
            let requested = ready.first { $0.deletingPathExtension().lastPathComponent + ".pending" == id }
            if showing {
                if case .recording(let current) = source, current == requested { notifications.requestedCapture = nil }
                return
            }
            notifications.requestedCapture = nil
            if let requested {
                seen.insert(requested)
                open(.recording(requested))
                return
            }
        }
        if !recording, !showing, let newest = ready.last, seen.insert(newest).inserted {
            open(.recording(newest))
        }
    }
}
