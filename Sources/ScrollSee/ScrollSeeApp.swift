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
