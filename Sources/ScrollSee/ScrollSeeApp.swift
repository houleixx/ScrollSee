import SwiftUI
import UserNotifications

final class CaptureNotifications: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, ObservableObject {
    @Published var requestedCapture: String?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // UIKit may update the scene snapshot as soon as completion runs. Keep
    // completion on the main queue even for test taps and dismissed alerts.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completion: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        DispatchQueue.main.async { completion([.banner, .list]) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completion: @escaping @Sendable () -> Void
    ) {
        let request = response.notification.request
        let shouldOpen = response.actionIdentifier == UNNotificationDefaultActionIdentifier
            && request.identifier != "notice-test"
        let id = request.content.userInfo["capture"] as? String ?? request.identifier
        DispatchQueue.main.async {
            if shouldOpen { self.requestedCapture = id }
            completion()
        }
    }
}


enum AppAppearance: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: tr("跟随系统")
        case .light: tr("浅色")
        case .dark: tr("深色")
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

// Only the narrow leading edge is reserved. Horizontal drags elsewhere
// still belong to the preview, web content, page tabs or editing handles.
extension View {
    func edgeSwipeClose(enabled: Bool = true, action: @escaping () -> Void) -> some View {
        overlay(alignment: .leading) {
            if enabled {
                Color.clear
                    .frame(width: 16)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 18, coordinateSpace: .global)
                            .onEnded { value in
                                let dx = value.translation.width
                                let dy = abs(value.translation.height)
                                guard dx >= 70, dx > dy * 1.7 else { return }
                                action()
                            }
                    )
                    .accessibilityHidden(true)
            }
        }
    }
}

// Pushed pages share the NavigationStack's actual UIKit transition. Re-enable
// its edge recognizer when SwiftUI hides the back button for custom close
// actions. Never emulate a pop with an onEnded drag: UIKit tracks the finger
// and decides whether to complete or cancel the transition.
extension View {
    @MainActor
    func nativePageBack(enabled: Bool = true, prepare: @escaping () -> Bool = { true }) -> some View {
        background {
            NativePageBack(enabled: enabled, prepare: prepare)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct NativePageBack: UIViewControllerRepresentable {
    let enabled: Bool
    let prepare: () -> Bool

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.enabled = enabled
        controller.prepare = prepare
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.enabled = enabled
        controller.prepare = prepare
        controller.installWhenAttached()
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: Void) {
        controller.restore()
    }

    // SwiftUI can attach a representable's view after its controller update,
    // and can change the navigation bar/pop state at the end of a push.
    // Observe the view's real attachment as well as controller appearance.
    final class AttachmentView: UIView {
        var onAttachment: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onAttachment?()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            onAttachment?()
        }
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var enabled = true
        var prepare: () -> Bool = { true }
        private weak var navigation: UINavigationController?
        private weak var page: UIViewController?
        private weak var originalDelegate: (any UIGestureRecognizerDelegate)?
        private var originalEnabled = false
        private var originalContentEnabled: Bool?
        private var pendingInstall: Task<Void, Never>?
        private var appearanceInstall: Task<Void, Never>?

        override func loadView() {
            let attachment = AttachmentView(frame: .zero)
            attachment.backgroundColor = .clear
            attachment.isUserInteractionEnabled = false
            attachment.onAttachment = { [weak self] in self?.installWhenAttached() }
            view = attachment
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent != nil {
                installWhenAttached()
            } else {
                restore()
            }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            installWhenAttached()
            // The SwiftUI toolbar preference can settle after didAppear.
            // Check again once the native transition/toolbar has settled.
            appearanceInstall?.cancel()
            appearanceInstall = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                self?.install()
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            restore()
        }

        func installWhenAttached() {
            guard pendingInstall == nil else { return }
            pendingInstall = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled, let self else { return }
                self.pendingInstall = nil
                self.install()
            }
        }

        // A representable embedded in a List/ScrollView can be hosted by a
        // different child controller from the actual navigation destination.
        // Match the real visible view hierarchy, not just controller.parent.
        private func visibleNavigation() -> (UINavigationController, UIViewController)? {
            guard isViewLoaded, let window = view.window else { return nil }
            func match(_ nav: UINavigationController) -> (UINavigationController, UIViewController)? {
                guard nav.viewControllers.count > 1,
                      let top = nav.topViewController,
                      let topView = top.viewIfLoaded,
                      topView.window === window,
                      view.isDescendant(of: topView) else { return nil }
                return (nav, top)
            }
            if let nav = navigationController, let result = match(nav) { return result }
            var responder: UIResponder? = view
            while let current = responder {
                if let controller = current as? UIViewController {
                    if let nav = controller as? UINavigationController, let result = match(nav) { return result }
                    if let nav = controller.navigationController, let result = match(nav) { return result }
                }
                responder = current.next
            }
            // Some SwiftUI hosting boundaries do not expose their navigation
            // controller through next/parent. Search only this window and
            // verify containment, so another stack or sheet is never changed.
            func find(in controller: UIViewController) -> (UINavigationController, UIViewController)? {
                if let nav = controller as? UINavigationController, let result = match(nav) { return result }
                for child in controller.children {
                    if let result = find(in: child) { return result }
                }
                return nil
            }
            return window.rootViewController.flatMap { find(in: $0) }
        }

        private func install() {
            guard let (nav, top) = visibleNavigation(),
                  let edge = nav.interactivePopGestureRecognizer else { return }

            // Do not alter the recognizer during a push or an interactive pop.
            // A completed/cancelled transition will be followed by appearance
            // or layout; also arrange a post-transition check explicitly.
            if let transition = nav.transitionCoordinator, transition.isAnimated {
                transition.animate(alongsideTransition: nil) { [weak self] _ in
                    self?.installWhenAttached()
                }
                return
            }

            if edge.delegate !== self {
                restoreDelegate()
                navigation = nav
                page = top
                // A child push can appear before the previous bridge's
                // disappearance callback. Preserve UIKit's original delegate.
                if let previous = edge.delegate as? Controller {
                    originalDelegate = previous.originalDelegate
                    originalEnabled = previous.originalEnabled
                    originalContentEnabled = previous.originalContentEnabled
                } else {
                    originalDelegate = edge.delegate
                    originalEnabled = edge.isEnabled
                    if #available(iOS 26.0, *) {
                        originalContentEnabled = nav.interactiveContentPopGestureRecognizer?.isEnabled
                    }
                }
                edge.delegate = self
            }
            navigation = nav
            page = top
            if !edge.isEnabled { edge.isEnabled = true }
            if #available(iOS 26.0, *) {
                nav.interactiveContentPopGestureRecognizer?.isEnabled = false
            }
        }

        private func restoreDelegate() {
            if let nav = navigation, let edge = nav.interactivePopGestureRecognizer,
               edge.delegate === self {
                edge.delegate = originalDelegate
                edge.isEnabled = originalEnabled
                if #available(iOS 26.0, *), let originalContentEnabled {
                    nav.interactiveContentPopGestureRecognizer?.isEnabled = originalContentEnabled
                }
            }
            navigation = nil
            page = nil
            originalDelegate = nil
            originalContentEnabled = nil
        }

        func restore() {
            pendingInstall?.cancel()
            pendingInstall = nil
            appearanceInstall?.cancel()
            appearanceInstall = nil
            restoreDelegate()
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard enabled, let nav = navigation,
                  nav.topViewController === page, nav.viewControllers.count > 1,
                  nav.transitionCoordinator?.isAnimated != true,
                  nav.presentedViewController == nil,
                  page?.presentedViewController == nil else { return false }
            return prepare()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // Give the system screen-edge pan precedence over content pans;
            // away from the edge the system recognizer fails immediately.
            otherGestureRecognizer is UIPanGestureRecognizer
        }
    }
}

@main
struct ScrollSee: App {
    @UIApplicationDelegateAdaptor(CaptureNotifications.self) private var notifications
    @AppStorage("tutorialCompleted") private var completed = false
    @AppStorage("appAppearance") private var appearance: AppAppearance = .system

    @AppStorage(AppLanguage.key, store: AppLanguage.defaults) private var language: AppLanguage = .system

    #if DEBUG
    init() {
        if ProcessInfo.processInfo.arguments.contains("-resetTutorialForUITests") {
            UserDefaults.standard.removeObject(forKey: "tutorialCompleted")
        }
        if ProcessInfo.processInfo.arguments.contains("-resetAppearanceForUITests") {
            appearance = .system
        }
    }
    #endif

    var body: some Scene {
        WindowGroup {
            Group {
                if completed {
                    Home(notifications: notifications, appearance: $appearance)
                } else {
                    Tutorial { completed = true }
                }
            }
            .environment(\.locale, Locale(identifier: language.resolved.rawValue))
            .preferredColorScheme(appearance.colorScheme)
        }
    }
}
