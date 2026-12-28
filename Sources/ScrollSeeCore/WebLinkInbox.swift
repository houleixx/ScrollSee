import Foundation

/// A small, atomic, cross-process queue containing only explicitly shared web links.
enum WebLinkInbox {
    static func validatedURL(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        return url
    }

    private static func directory(in root: URL) -> URL {
        root.appendingPathComponent("WebLinks", isDirectory: true)
    }

    static func enqueue(_ url: URL, in root: URL) throws {
        guard let url = validatedURL(url.absoluteString) else { throw URLError(.badURL) }
        let folder = directory(in: root)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = String(format: "%020.6f", Date().timeIntervalSince1970) + "-" + UUID().uuidString
        try Data(url.absoluteString.utf8).write(to: folder.appendingPathComponent(name + ".weburl"), options: .atomic)
    }

    static func take(in root: URL) -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory(in: root),
            includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        for file in files.filter({ $0.pathExtension == "weburl" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let url = (try? String(contentsOf: file, encoding: .utf8)).flatMap(validatedURL)
            do { try FileManager.default.removeItem(at: file) } catch { continue }
            if let url { return url }
        }
        return nil
    }
}
