import PhotosUI
import SwiftUI
import UserNotifications

struct Home: View {
    @Environment(\.scenePhase) private var phase
    @State private var selection = [PhotosPickerItem]()
    @State private var chooseDirection = false
    @State private var video: PhotosPickerItem?
    @State private var sessions = [URL]()
    @State private var source: Source?
    @State private var showing = false
    @State private var loading = false
    @State private var error: String?
    @State private var notified = false
    @State private var tutorial = false
    @State private var seen = Set<URL>()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Text("ScrollSee").font(.system(.largeTitle, design: .rounded, weight: .bold))
                        Spacer()
                        Button {
                            tutorial = true
                        } label: {
                            Image(systemName: "questionmark.circle").font(.title3)
                                .frame(width: 44, height: 44).background(.background, in: Circle())
                        }.accessibilityLabel("使用教程")
                        if !notified {
                            Button {
                                Task {
                                    notified =
                                        (try? await UNUserNotificationCenter.current()
                                            .requestAuthorization(options: [.alert])) == true
                                    if !notified { error = "请在系统设置中允许 ScrollSee 通知，或直接返回应用查看。" }
                                }
                            } label: {
                                Image(systemName: "bell.badge").font(.title3)
                                    .frame(width: 44, height: 44).background(.background, in: Circle())
                            }.accessibilityLabel("开启完成通知")
                        }
                    }
                    CaptureCard()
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
                        step(3, "停止后，轻点通知或返回这里预览。")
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
        .tint(.lagoon)
        .task {
            Inbox.removeAbandonedCaptures()
            refresh()
            notified =
                await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
        }
        .fullScreenCover(isPresented: $tutorial, onDismiss: refresh) {
            Tutorial { tutorial = false }
        }
        .onChange(of: phase) { if phase == .active { refresh() } }
        .onChange(of: selection) {
            if selection.count > 1 { chooseDirection = true }
            else if selection.count == 1 { importPhotos(.vertical) }
        }
        .confirmationDialog("按选择顺序拼接，预览时可调整接缝", isPresented: $chooseDirection, titleVisibility: .visible) {
            Button("上下拼接 · 自动去重") { importPhotos(.vertical) }
            Button("左右拼接") { importPhotos(.horizontal) }
            Button("取消", role: .cancel) { selection = [] }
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

    private func importPhotos(_ direction: JoinDirection) {
        let items = selection
        load {
            var data = [Data]()
            for item in items {
                guard let bytes = try await item.loadTransferable(type: Data.self) else {
                    throw StitchError.unreadable
                }
                data.append(bytes)
            }
            return .photos(data, direction: direction)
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
        if !tutorial, !loading, !showing, !chooseDirection, let newest = sessions.last, seen.insert(newest).inserted {
            open(.recording(newest))
        }
    }
}
