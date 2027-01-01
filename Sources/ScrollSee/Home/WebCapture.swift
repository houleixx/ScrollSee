import SwiftUI
import WebKit

@MainActor
final class WebCaptureBrowser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    @Published var address = ""
    @Published private(set) var loading = false
    @Published private(set) var loaded = false
    @Published private(set) var canGoBack = false
    @Published private(set) var progress: Double?
    @Published private(set) var stage = ""
    @Published var error: String?

    override init() {
        webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.scrollView.contentInsetAdjustmentBehavior = .never
    }

    func load() {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = text.contains("://") ? text : "https://" + text
        guard let url = URL(string: candidate), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host != nil else {
            error = tr("请输入有效的 HTTP 或 HTTPS 网页地址。")
            return
        }
        loaded = false
        loading = true
        webView.load(URLRequest(url: url))
    }

    func back() { webView.goBack() }
    func reload() { webView.reload() }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loaded = false
        loading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        loaded = true
        address = webView.url?.absoluteString ?? address
        canGoBack = webView.canGoBack
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded = false
        loading = false
        error = tr("网页进程已停止，请刷新后重试。")
    }

    #if DEBUG
    func loadFixture() {
        let html = """
        <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>body{margin:0;font:22px sans-serif}section{height:700px;padding:20px;box-sizing:border-box}
        header{position:sticky;top:0;background:#ced} aside{position:fixed;bottom:0;background:#ccc}</style>
        <header>ScrollSee test</header><section style="background:#fdd">Top</section>
        <section style="background:#dfd">Middle</section><section style="background:#ddf">Bottom</section>
        <aside>Fixed</aside>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }
    #endif

    private func failed(_ failure: any Error) {
        loading = false
        loaded = false
        canGoBack = webView.canGoBack
        if (failure as NSError).code != NSURLErrorCancelled { error = failure.localizedDescription }
    }

    private enum CaptureFailure: LocalizedError {
        case changed, noPage
        var errorDescription: String? {
            switch self {
            case .changed: tr("网页正在改变或无限滚动，无法可靠截取整页。请等待加载完成后重试。")
            case .noPage: tr("请先打开并加载完成一个网页。")
            }
        }
    }

    func capture() async throws -> Data {
        guard loaded, !loading, progress == nil else { throw CaptureFailure.noPage }
        let url = webView.url
        let scroll = webView.scrollView
        let originalOffset = scroll.contentOffset
        let viewport = webView.bounds.size
        guard viewport.width > 0, viewport.height > 0 else { throw CaptureFailure.noPage }
        progress = 0
        stage = tr("正在加载整页")
        defer {
            progress = nil
            stage = ""
        }

        // Fixed overlays obscure content; sticky items remain in normal flow.
        // The temporary attributes and style are restored after capture/cancel.
        let prepare = """
        (() => {
          const style = document.createElement('style');
          style.id = 'scrollsee-capture-style';
          style.textContent =
            '*{scroll-behavior:auto!important;animation-play-state:paused!important;transition:none!important}' +
            '[data-scrollsee-capture="fixed"]{visibility:hidden!important}' +
            '[data-scrollsee-capture="sticky"]{position:relative!important;inset:auto!important}';
          document.documentElement.appendChild(style);
          window.__scrollSeeCaptureNodes = [];
          for (const node of document.querySelectorAll('body *')) {
            const position = getComputedStyle(node).position;
            if (position === 'fixed' || position === 'sticky') {
              window.__scrollSeeCaptureNodes.push([node, node.getAttribute('data-scrollsee-capture')]);
              node.setAttribute('data-scrollsee-capture', position);
            }
          }
          return true;
        })()
        """
        let restore = """
        (() => {
          for (const [node, old] of (window.__scrollSeeCaptureNodes || [])) {
            if (old === null) node.removeAttribute('data-scrollsee-capture');
            else node.setAttribute('data-scrollsee-capture', old);
          }
          delete window.__scrollSeeCaptureNodes;
          document.getElementById('scrollsee-capture-style')?.remove();
          return true;
        })()
        """

        func finish() async {
            if webView.url == url {
                _ = try? await webView.evaluateJavaScript(restore)
                scroll.setContentOffset(originalOffset, animated: false)
            }
        }

        func checkPage() throws {
            try Task.checkCancellation()
            guard webView.url == url, loaded, !loading, webView.bounds.size == viewport else { throw CaptureFailure.changed }
        }

        func pageHeight() -> CGFloat { max(viewport.height, scroll.contentSize.height) }

        func settle(at y: CGFloat) async throws {
            try checkPage()
            scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            try await Task.sleep(for: .milliseconds(180))
            // Trigger lazy-loaded images and give visible resources a bounded time.
            for _ in 0..<5 {
                try checkPage()
                let pending = try? await webView.evaluateJavaScript("""
                    Array.from(document.images).some(img => {
                      const r=img.getBoundingClientRect();
                      return !img.complete && r.bottom>0 && r.top<innerHeight;
                    })
                    """) as? Bool
                if pending != true { break }
                try await Task.sleep(for: .milliseconds(180))
            }
        }

        func checkBudget(scale: CGFloat, height: CGFloat) throws {
            let w = (viewport.width * scale).rounded()
            let h = (height * scale).rounded()
            guard w > 0, h > 0, w <= 16000, h <= 16000, w * h <= 14_000_000
            else { throw StitchError.limit }
        }

        do {
            _ = try await webView.evaluateJavaScript(prepare)
            let screenScale = max(1, webView.traitCollection.displayScale)
            // First walk through the page to trigger lazy content, then capture.
            // A hard bound prevents endless feeds from consuming memory/time.
            var y: CGFloat = 0
            var reachedEnd = false
            for _ in 0..<40 {
                try checkBudget(scale: screenScale, height: pageHeight())
                let end = max(0, pageHeight() - viewport.height)
                try await settle(at: min(y, end))
                progress = min(0.25, (y + viewport.height) / pageHeight() * 0.25)
                if y >= max(0, pageHeight() - viewport.height) {
                    try await Task.sleep(for: .milliseconds(250))
                    if y >= max(0, pageHeight() - viewport.height) { reachedEnd = true; break }
                }
                y += viewport.height * 0.85
            }
            guard reachedEnd else { throw CaptureFailure.changed }

            try await settle(at: 0)
            let height = pageHeight()
            stage = tr("正在截取高清长图")
            let config = WKSnapshotConfiguration()
            config.rect = CGRect(origin: .zero, size: viewport)
            config.afterScreenUpdates = true
            let first = try await webView.takeSnapshot(configuration: config)
            guard let firstImage = first.cgImage else { throw StitchError.unreadable }
            let scale = CGFloat(firstImage.width) / viewport.width
            try checkBudget(scale: scale, height: height)
            try checkPage()
            guard abs(pageHeight() - height) <= 1 / scale, abs(scroll.contentOffset.y) <= 1 / scale
            else { throw CaptureFailure.changed }
            let outputHeight = Int(((height - viewport.height) * scale).rounded()) + firstImage.height
            let composer = try WebTileComposer(width: firstImage.width, height: outputHeight)
            try composer.append(firstImage, at: 0)
            while composer.written < composer.height {
                try checkPage()
                guard abs(pageHeight() - height) <= 1 / scale else { throw CaptureFailure.changed }
                // Two pixels of overlap avoid rounding gaps; bottom clamping is
                // handled by the composer using the actual scroll offset.
                let next = CGFloat(max(0, composer.written - 2)) / scale
                try await settle(at: min(next, max(0, height - viewport.height)))
                let origin = Int((scroll.contentOffset.y * scale).rounded())
                let snapshot = try await webView.takeSnapshot(configuration: config)
                guard let tile = snapshot.cgImage else { throw StitchError.unreadable }
                try checkPage()
                guard abs(pageHeight() - height) <= 1 / scale,
                      Int((scroll.contentOffset.y * scale).rounded()) == origin else { throw CaptureFailure.changed }
                try composer.append(tile, at: origin)
                progress = 0.25 + 0.75 * Double(composer.written) / Double(composer.height)
            }
            guard let data = UIImage(cgImage: try composer.image()).pngData() else { throw StitchError.unreadable }
            await finish()
            return data
        } catch {
            await finish()
            throw error
        }
    }
}

struct WebCapture: View {
    @Environment(\.colorScheme) private var scheme
    var initialURL: URL? = nil
    let onCapture: (Recent) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var browser = WebCaptureBrowser()
    @State private var captureTask: Task<Void, Never>?
    @FocusState private var editing: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button { browser.back() } label: { Image(systemName: "chevron.left") }
                        .disabled(!browser.canGoBack)
                        .accessibilityLabel(tr("返回上一页"))
                    TextField(tr("输入或粘贴网址"), text: $browser.address)
                        .textContentType(.URL).keyboardType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.go).focused($editing)
                        .onSubmit { open() }
                    if browser.loaded && !editing {
                        Button { browser.reload() } label: { Image(systemName: "arrow.clockwise") }
                            .accessibilityLabel(tr("刷新网页"))
                    } else {
                        Button(tr("打开")) { open() }
                            .disabled(browser.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(12)
                .background {
                    if scheme == .dark { Color.panel } else { Rectangle().fill(.regularMaterial) }
                }
                .disabled(captureTask != nil)

                ZStack(alignment: .top) {
                    WebPageView(webView: browser.webView)
                        .allowsHitTesting(captureTask == nil)
                    if browser.loading { ProgressView().padding(16) }
                    if !browser.loaded && !browser.loading && browser.webView.url == nil {
                        ContentUnavailableView(tr("网页整页截图"), systemImage: "globe",
                            description: Text(tr("输入网址，或从浏览器分享至 ScrollSee。")))
                            .background(Color.page)
                    }
                }
                Divider()
                // Both footer states reserve the same space. Changing the
                // viewport while the capture is running invalidates tile coordinates.
                ZStack {
                    Button {
                        editing = false
                        captureTask = Task {
                            defer { captureTask = nil }
                            do {
                                let data = try await browser.capture()
                                try Task.checkCancellation()
                                let item = try await Recent.store(.webPage(data))
                                onCapture(item)
                            } catch is CancellationError {
                            } catch { browser.error = error.localizedDescription }
                        }
                    } label: {
                        Label(tr("截取整页"), systemImage: "camera.viewfinder")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                        .tint(Color.primaryFill)
                        .foregroundStyle(Color.primaryInk)
                        .overlay(Capsule().strokeBorder(Color.buttonEdge, lineWidth: 1))
                        .disabled(!browser.loaded || browser.loading || captureTask != nil)
                        .padding(14)
                        .opacity(browser.progress == nil ? 1 : 0)
                        .allowsHitTesting(browser.progress == nil)
                        .accessibilityHidden(browser.progress != nil)
                    VStack(spacing: 6) {
                        ProgressView(value: browser.progress ?? 0)
                        HStack {
                            Text(browser.stage.isEmpty ? tr("正在加载整页") : browser.stage)
                                .font(.subheadline).lineLimit(1)
                            Spacer()
                            Button(tr("取消")) { captureTask?.cancel() }.tint(.dismissInk)
                        }
                    }.padding(14)
                        .opacity(browser.progress == nil ? 0 : 1)
                        .allowsHitTesting(browser.progress != nil)
                        .accessibilityHidden(browser.progress == nil)
                }
            }
            .background(Color.screen)
            .navigationTitle(tr("网页截图")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("关闭")) { dismiss() }.tint(.dismissInk).disabled(captureTask != nil)
                }
            }
        }
        .tint(.flatAction)
        .interactiveDismissDisabled(captureTask != nil)
        .edgeSwipeClose(enabled: captureTask == nil) { dismiss() }
        .onDisappear { captureTask?.cancel() }
        .task {
            if let initialURL, browser.address.isEmpty {
                browser.address = initialURL.absoluteString
                browser.load()
                return
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-webCaptureFixture") { browser.loadFixture() }
            #endif
        }
        .alert(tr("提示"), isPresented: Binding(get: { browser.error != nil }, set: { if !$0 { browser.error = nil } })) {
            Button(tr("好")) {}
        } message: { Text(browser.error ?? "") }
    }

    private func open() {
        editing = false
        browser.load()
    }
}

private struct WebPageView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
