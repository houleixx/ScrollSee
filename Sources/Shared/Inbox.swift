import Foundation

enum Inbox {
    static var root: URL? {
        guard let group = Bundle.main.infoDictionary?["SharedGroup"] as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    static func markOpened(_ folder: URL) {
        try? Data().write(to: folder.appendingPathComponent(".opened"))
    }

    static func wasOpened(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(".opened").path)
    }

    static func removeAbandonedCaptures() {
        for directory in sessions("pending") {
            guard let start = Double(directory.deletingPathExtension().lastPathComponent),
                Date().timeIntervalSince1970 - start > 86400
            else { continue }
            try? FileManager.default.removeItem(at: directory)
        }
    }

    static func sessions(_ suffix: String) -> [URL] {
        guard let root else { return [] }
        let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        return (files ?? []).filter { $0.pathExtension == suffix }.sorted {
            $0.lastPathComponent < $1.lastPathComponent
        }
    }
}
