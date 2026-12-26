import PhotosUI
import SwiftUI
import UserNotifications

struct Home: View {
    @Environment(\.scenePhase) private var phase
    @State private var selection = [PhotosPickerItem]()
    @State private var video: PhotosPickerItem?
    @State private var sessions = [URL]()
    @State private var source: Source?
    @State private var showing = false
    @State private var loading = false
    @State private var error: String?
    @State private var notified = false
    @State private var seen = Set<URL>()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("滚动截图", systemImage: "rectangle.portrait.on.rectangle.portrait")
                                .font(.title2.bold())
                            Text("轻点右侧录制按钮，切换到目标页面后，缓慢向上滑动。")
                                .font(.subheadline).foregroundStyle(.white.opacity(0.88))
                        }
                        Spacer()
                        CapturePicker().frame(width: 64, height: 64).clipShape(Circle())
                    }
                    .padding(24).foregroundStyle(.white)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.08, green: 0.21, blue: 0.29), .teal],
                            startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 26))
                    VStack(spacing: 0) {
                        PhotosPicker(
                            selection: $selection, maxSelectionCount: 12, selectionBehavior: .ordered,
                            matching: .images
                        ) {
                            row("photo.stack", "拼接截图", "从上到下选择，保留至少半屏重叠")
                        }
                        Divider().padding(.leading, 60)
                        PhotosPicker(selection: $video, matching: .videos) {
                            row("film", "导入录屏", "选择 60 秒以内的竖屏视频")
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
                    VStack(alignment: .leading, spacing: 12) {
                        Text("从控制中心开始").font(.headline)
                        Text("长按屏幕录制，选择 ScrollSee 并开始直播。完成后停止录制，轻点通知或返回这里预览。")
                        Text("仅在本机处理画面，不录制声音。录制前请隐藏敏感信息。关闭预览后会清除本次临时素材。")
                        if !notified {
                            Button("开启完成通知") {
                                Task {
                                    notified =
                                        (try? await UNUserNotificationCenter.current().requestAuthorization(
                                            options: [.alert])) == true
                                    if !notified { error = "请在系统设置中允许 ScrollSee 通知，或直接返回应用查看。" }
                                }
                            }
                        }
                    }.font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 6)
                }.padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("ScrollSee")
            .disabled(loading)
            .overlay {
                if loading {
                    ProgressView("正在导入").padding().background(
                        .regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .tint(.teal)
        .task {
            Inbox.removeAbandonedCaptures()
            refresh()
            notified =
                await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
        }
        .onChange(of: phase) { if phase == .active { refresh() } }
        .onChange(of: selection) {
            let items = selection
            guard !items.isEmpty else { return }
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

    nonisolated private func row(_ icon: String, _ title: String, _ caption: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title2).frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }.tint(.primary)
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
        }.padding().contentShape(Rectangle())
    }

    private func load(_ action: @escaping @MainActor () async throws -> Source) {
        loading = true
        Task {
            defer {
                selection = []
                video = nil
                loading = false
            }
            do { open(try await action()) } catch { self.error = error.localizedDescription }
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

    private func refresh() {
        sessions = Inbox.sessions("ready")
        if !loading, !showing, let newest = sessions.last, seen.insert(newest).inserted {
            open(.recording(newest))
        }
    }
}
