import SwiftUI

@main
struct ScrollSee: App {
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
            if completed { Home() } else { Tutorial { completed = true } }
        }
    }
}
