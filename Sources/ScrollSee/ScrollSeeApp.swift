import SwiftUI
import UserNotifications
#if DEBUG
import OSLog
#endif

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

// Keep NavigationStack's native push. Older systems use its edge pop; on
// iOS 26+ a UIKit percent-driven pop restores the interaction when the
// hidden root toolbar prevents the system recognizer from completing.
// The actual navigation transition follows the finger and can be cancelled.
extension View {
    @MainActor
    func nativePageBack(enabled: Bool = true, prepare: @escaping () -> Bool = { true }) -> some View {
        overlay(alignment: .topLeading) {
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

    // A real UIKit navigation transition, not a SwiftUI drag that dismisses
    // on release. UIKit owns the navigation stack and cancellation; the
    // animator provides the standard leading-edge/parallax movement.
    @MainActor
    final class EdgePopAnimator: NSObject, UIViewControllerAnimatedTransitioning {
        func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
            0.35
        }

        func animateTransition(using context: any UIViewControllerContextTransitioning) {
            guard let from = context.view(forKey: .from),
                  let to = context.view(forKey: .to),
                  let destination = context.viewController(forKey: .to) else {
                context.completeTransition(false)
                return
            }
            let container = context.containerView
            let width = max(container.bounds.width, 1)
            let fromTransform = from.transform
            let toTransform = to.transform
            to.frame = context.finalFrame(for: destination)
            container.insertSubview(to, belowSubview: from)
            to.transform = toTransform.translatedBy(x: -width * 0.28, y: 0)
            UIView.animate(withDuration: transitionDuration(using: context),
                           delay: 0, options: [.curveLinear, .allowUserInteraction]) {
                from.transform = fromTransform.translatedBy(x: width, y: 0)
                to.transform = toTransform
            } completion: { _ in
                let cancelled = context.transitionWasCancelled
                from.transform = fromTransform
                to.transform = toTransform
                if cancelled { to.removeFromSuperview() }
                context.completeTransition(!cancelled)
            }
        }
    }

    // Install only for the duration of an edge pop. Forward the original
    // SwiftUI navigation delegate's callbacks so its path stays synchronized.
    @MainActor
    final class EdgePopSession: NSObject, UINavigationControllerDelegate {
        weak var navigation: UINavigationController?
        weak var original: (any UINavigationControllerDelegate)?
        let driver = UIPercentDrivenInteractiveTransition()
        private let animator = EdgePopAnimator()
        var onCompletion: (() -> Void)?

        init(navigation: UINavigationController) {
            self.navigation = navigation
            original = navigation.delegate
            super.init()
            driver.completionCurve = .easeOut
        }

        func navigationController(
            _ navigationController: UINavigationController,
            animationControllerFor operation: UINavigationController.Operation,
            from fromVC: UIViewController, to toVC: UIViewController
        ) -> (any UIViewControllerAnimatedTransitioning)? {
            if operation == .pop { return animator }
            return original?.navigationController?(
                navigationController, animationControllerFor: operation, from: fromVC, to: toVC)
        }

        func navigationController(
            _ navigationController: UINavigationController,
            interactionControllerFor animationController: any UIViewControllerAnimatedTransitioning
        ) -> (any UIViewControllerInteractiveTransitioning)? {
            if animationController === animator { return driver }
            return original?.navigationController?(navigationController, interactionControllerFor: animationController)
        }

        func navigationController(_ navigationController: UINavigationController,
                                  willShow viewController: UIViewController, animated: Bool) {
            original?.navigationController?(navigationController, willShow: viewController, animated: animated)
        }

        func navigationController(_ navigationController: UINavigationController,
                                  didShow viewController: UIViewController, animated: Bool) {
            original?.navigationController?(navigationController, didShow: viewController, animated: animated)
            restore()
        }

        func restore() {
            if let navigation, navigation.delegate === self { navigation.delegate = original }
            let completed = onCompletion
            onCompletion = nil
            completed?()
        }
    }

    final class PageEdgePan: UIScreenEdgePanGestureRecognizer {
        weak var owner: Controller?
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var enabled = true
        var prepare: () -> Bool = { true }
        private weak var navigation: UINavigationController?
        private weak var page: UIViewController?
        private weak var activePop: UIGestureRecognizer?
        private weak var originalDelegate: (any UIGestureRecognizerDelegate)?
        private var originalEnabled = false
        private var originalContentEnabled: Bool?
        private var customEdge: PageEdgePan?
        private var session: EdgePopSession?
        private var dragProgress: CGFloat = 0
        #if DEBUG
        private let popLog = Logger(subsystem: "com.holly.ScrollSee", category: "NativePageBack")
        private var lastInstallLog = ""
        private let diagnosticID = String(UUID().uuidString.prefix(8))
        #endif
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

        private func traceInstall(_ message: String) {
            #if DEBUG
            guard lastInstallLog != message else { return }
            lastInstallLog = message
            popLog.notice("[\(self.diagnosticID, privacy: .public)] \(message, privacy: .public)")
            #endif
        }

        private func install() {
            guard session == nil, let (nav, top) = visibleNavigation(),
                  let edge = nav.interactivePopGestureRecognizer else {
                traceInstall("No visible navigation destination; attached=\(isViewLoaded && view.window != nil)")
                return
            }
            if let transition = nav.transitionCoordinator, transition.isAnimated {
                transition.animate(alongsideTransition: nil) { [weak self] _ in
                    self?.installWhenAttached()
                }
                return
            }

            if #available(iOS 26.0, *) {
                if customEdge == nil || navigation !== nav {
                    restoreDelegate()
                    // A nested destination can appear before the old bridge
                    // disappears. Release its recognizer and restore UIKit
                    // flags before installing the new owner.
                    for case let previous as PageEdgePan in nav.view.gestureRecognizers ?? [] {
                        previous.owner?.restoreDelegate()
                    }
                    navigation = nav
                    page = top
                    originalEnabled = edge.isEnabled
                    originalContentEnabled = nav.interactiveContentPopGestureRecognizer?.isEnabled
                    let gesture = PageEdgePan(target: self, action: #selector(handleEdge(_:)))
                    gesture.owner = self
                    gesture.edges = .left
                    gesture.delegate = self
                    gesture.maximumNumberOfTouches = 1
                    nav.view.addGestureRecognizer(gesture)
                    customEdge = gesture
                    activePop = gesture
                }
                page = top
                if edge.isEnabled { edge.isEnabled = false }
                if nav.interactiveContentPopGestureRecognizer?.isEnabled == true {
                    nav.interactiveContentPopGestureRecognizer?.isEnabled = false
                }
                traceInstall("Installed UIKit interactive edge transition; depth=\(nav.viewControllers.count)")
            } else {
                if edge.delegate !== self {
                    restoreDelegate()
                    navigation = nav
                    page = top
                    activePop = edge
                    if let previous = edge.delegate as? Controller {
                        originalDelegate = previous.originalDelegate
                        originalEnabled = previous.originalEnabled
                    } else {
                        originalDelegate = edge.delegate
                        originalEnabled = edge.isEnabled
                    }
                    edge.delegate = self
                }
                navigation = nav
                page = top
                if !edge.isEnabled { edge.isEnabled = true }
                traceInstall("Installed native edge transition; depth=\(nav.viewControllers.count)")
            }
        }

        private func restoreDelegate() {
            if let nav = navigation {
                if let gesture = customEdge {
                    traceInstall("Removing UIKit edge recognizer; depth=\(nav.viewControllers.count)")
                    gesture.view?.removeGestureRecognizer(gesture)
                    nav.interactivePopGestureRecognizer?.isEnabled = originalEnabled
                    if #available(iOS 26.0, *), let originalContentEnabled {
                        nav.interactiveContentPopGestureRecognizer?.isEnabled = originalContentEnabled
                    }
                } else if let pop = activePop, pop.delegate === self {
                    pop.delegate = originalDelegate
                    pop.isEnabled = originalEnabled
                }
            }
            navigation = nil
            page = nil
            activePop = nil
            customEdge = nil
            originalDelegate = nil
            originalContentEnabled = nil
        }

        @objc private func handleEdge(_ gesture: PageEdgePan) {
            switch gesture.state {
            case .began:
                guard session == nil, let nav = navigation, nav.topViewController === page else { return }
                let interaction = EdgePopSession(navigation: nav)
                session = interaction
                dragProgress = 0
                // Retain the bridge through the interactive transition:
                // SwiftUI may dismantle a destination while UIKit is
                // settling the pop, but the edge must remain responsive.
                interaction.onCompletion = { [self] in
                    session = nil
                    if visibleNavigation() == nil {
                        restoreDelegate()
                    } else {
                        installWhenAttached()
                    }
                }
                nav.delegate = interaction
                guard nav.popViewController(animated: true) != nil else {
                    interaction.restore()
                    return
                }
                // Keep the delegate alive through SwiftUI dismantling the
                // source view, and restore it after UIKit settles the stack.
                if let transition = nav.transitionCoordinator {
                    transition.animate(alongsideTransition: nil) { [interaction] _ in
                        Task { @MainActor in
                            await Task.yield()
                            interaction.restore()
                        }
                    }
                }
                #if DEBUG
                popLog.notice("UIKit interactive pop started")
                #endif
            case .changed:
                guard let session, let view = gesture.view else { return }
                dragProgress = min(max(gesture.translation(in: view).x / max(view.bounds.width, 1), 0), 1)
                session.driver.update(dragProgress)
            case .ended:
                guard let session, let view = gesture.view else { return }
                let progress = min(max(gesture.translation(in: view).x / max(view.bounds.width, 1), 0), 1)
                let velocity = gesture.velocity(in: view).x
                if progress >= 0.5 || (progress >= 0.20 && velocity > 650) {
                    session.driver.finish()
                } else {
                    session.driver.cancel()
                }
            case .cancelled, .failed:
                session?.driver.cancel()
            default:
                break
            }
        }

        func restore() {
            pendingInstall?.cancel()
            pendingInstall = nil
            appearanceInstall?.cancel()
            appearanceInstall = nil
            // Let UIKit finish/cancel before removing the active edge.
            if session == nil { restoreDelegate() }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard enabled, session == nil, let nav = navigation,
                  gestureRecognizer === activePop,
                  nav.topViewController === page, nav.viewControllers.count > 1,
                  nav.transitionCoordinator?.isAnimated != true,
                  nav.presentedViewController == nil,
                  page?.presentedViewController == nil else {
                #if DEBUG
                popLog.notice("Native gesture blocked by destination or transition state")
                #endif
                return false
            }
            if let pan = gestureRecognizer as? UIPanGestureRecognizer {
                let velocity = pan.velocity(in: nav.view)
                guard velocity.x > 0, velocity.x > abs(velocity.y) else { return false }
            }
            let allowed = prepare()
            #if DEBUG
            popLog.notice("Native gesture begin: prepare=\(allowed)")
            #endif
            return allowed
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // SwiftUI's DragGesture is not always backed by a public
            // UIPanGestureRecognizer (notably in the nested seam editor).
            // All recognizers on the navigation content must wait for the
            // edge recognizer to fail. Off the edge it fails immediately.
            guard gestureRecognizer === activePop,
                  let navView = navigation?.viewIfLoaded,
                  let otherView = otherGestureRecognizer.view else { return false }
            return otherView === navView || otherView.isDescendant(of: navView)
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
