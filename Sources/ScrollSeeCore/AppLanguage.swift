import Foundation

enum AppLanguage: String, CaseIterable {
    case system
    case chinese = "zh-Hans"
    case english = "en"

    static let key = "appLanguage"

    // The main app and both extensions use the same preference when signed.
    // UserDefaults supports concurrent reads and writes. Reuse the suite for all lookups.
    nonisolated(unsafe) static let defaults: UserDefaults = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SharedGroup") as? String,
              FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil,
              let shared = UserDefaults(suiteName: group) else { return .standard }
        return shared
    }()

    static var current: Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .system
    }

    var resolved: Self {
        guard self == .system else { return self }
        let preferred = Bundle.preferredLocalizations(from: ["en", "zh-Hans"])
        return preferred.first == "zh-Hans" ? .chinese : .english
    }

    var title: String {
        switch self {
        case .system: tr("跟随系统")
        case .chinese: "简体中文"
        case .english: "English"
        }
    }

    static let englishBundle = Bundle.main.url(forResource: "en", withExtension: "lproj")
        .flatMap(Bundle.init(url:))
}

// Chinese source strings double as keys and as the fallback for missing translations.
func tr(_ key: String) -> String {
    guard AppLanguage.current.resolved == .english else { return key }
    return AppLanguage.englishBundle?.localizedString(forKey: key, value: key, table: nil) ?? key
}
