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

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let request = response.notification.request
        guard request.identifier != "notice-test" else { return }
        let id = request.content.userInfo["capture"] as? String ?? request.identifier
        await MainActor.run { requestedCapture = id }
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
