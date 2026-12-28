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


@main
struct ScrollSee: App {
    @UIApplicationDelegateAdaptor(CaptureNotifications.self) private var notifications
    @AppStorage("tutorialCompleted") private var completed = false

    #if DEBUG
    init() {
        if ProcessInfo.processInfo.arguments.contains("-resetTutorialForUITests") {
            UserDefaults.standard.removeObject(forKey: "tutorialCompleted")
        }
    }
    #endif

    var body: some Scene {
        WindowGroup {
            if completed { Home(notifications: notifications) } else { Tutorial { completed = true } }
        }
    }
}
