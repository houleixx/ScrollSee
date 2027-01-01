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

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var enabled = true
        var prepare: () -> Bool = { true }
        private weak var navigation: UINavigationController?
        private weak var page: UIViewController?
        private weak var originalDelegate: (any UIGestureRecognizerDelegate)?
        private var originalEnabled = false
        private var originalContentEnabled: Bool?

        override func loadView() {
            view = UIView(frame: .zero)
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent != nil { installWhenAttached() }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            installWhenAttached()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            restore()
        }

        func installWhenAttached() {
            // SwiftUI can set navigation-bar and recognizer state in the same
            // update pass. Install after that pass, only for the visible page.
            Task { @MainActor [weak self] in
                await Task.yield()
                self?.install()
            }
        }

        private func install() {
            guard isViewLoaded, view.window != nil,
                  let nav = navigationController,
                  let top = nav.topViewController,
                  nav.viewControllers.count > 1,
                  let edge = nav.interactivePopGestureRecognizer else { return }
            // Verify that the bridge belongs to the visible navigation page.
            var ancestor: UIViewController? = self
            while let current = ancestor, current !== top {
                ancestor = current.parent
            }
            guard ancestor === top else { return }

            if edge.delegate !== self {
                restore()
                navigation = nav
                page = top
                // A child push can appear before the previous bridge's
                // disappearance callback. Keep the system delegate, not a
                // chain of temporary page delegates.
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
            // iOS 26 also offers a full-content pop gesture; the editor and
            // tutorial need center drags for image adjustments and paging.
            if #available(iOS 26.0, *) {
                nav.interactiveContentPopGestureRecognizer?.isEnabled = false
            }
        }

        func restore() {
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

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard enabled, let nav = navigation,
                  nav.topViewController === page, nav.viewControllers.count > 1,
                  nav.transitionCoordinator == nil, nav.presentedViewController == nil,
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
