import Foundation

struct Mark: Codable, Equatable, Sendable {
    let rect: CGRect
    let hide: Bool
}

struct Watermark: Codable, Equatable, Sendable {
    enum Ink: String, CaseIterable, Codable, Sendable {
        case white, black, mint
        var title: String {
            switch self {
            case .white: "白色"
            case .black: "黑色"
            case .mint: "薄荷绿"
            }
        }
    }

    enum Position: String, CaseIterable, Codable, Sendable {
        case topLeft, topRight, center, bottomLeft, bottomRight
        var title: String {
            switch self {
            case .topLeft: "左上"
            case .topRight: "右上"
            case .center: "居中"
            case .bottomLeft: "左下"
            case .bottomRight: "右下"
            }
        }
    }

    var text = "ScrollSee"
    var ink = Ink.white
    var position = Position.bottomRight
    var size = 0.04
    var opacity = 0.65

    var visibleText: String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
            .components(separatedBy: .newlines).joined(separator: " ")
    }

    func availableRect(in content: CGRect) -> CGRect {
        let padding = min(content.width, content.height) * 0.035
        return content.insetBy(dx: padding, dy: padding)
    }

    func textRect(size: CGSize, in content: CGRect) -> CGRect {
        let area = availableRect(in: content)
        let width = min(size.width, area.width)
        let height = min(size.height, area.height)
        let x: CGFloat
        let y: CGFloat
        switch position {
        case .topLeft, .bottomLeft: x = area.minX
        case .topRight, .bottomRight: x = area.maxX - width
        case .center: x = area.midX - width / 2
        }
        switch position {
        case .topLeft, .topRight: y = area.minY
        case .bottomLeft, .bottomRight: y = area.maxY - height
        case .center: y = area.midY - height / 2
        }
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

struct Edits: Codable, Equatable, Sendable {
    var cleanup = Cleanup()
    var cuts: [Range<Int>]?
    var top = 0.0
    var bottom = 0.0
    var marks = [Mark]()
    var decoration: FrameDecoration?
    var watermark: Watermark?
}

struct Recent: Identifiable, Sendable {
    enum Kind: Codable, Sendable {
        case recording
        case photos(Int, JoinDirection)
        case movie(String)
        case webPage
    }

    struct State: Codable, Sendable {
        let created: Date
        let kind: Kind
        var edits = Edits()
        var redo = [Mark]()
        var saved: Edits?
        var thumbnail: Data?

        var status: String {
            if saved == edits { return "已保存" }
            if saved != nil { return "有新编辑" }
            return edits == Edits() ? "未保存" : "已编辑"
        }
    }

    let id: URL
    var state: State
    private static let manifest = "project.plist"

    static var imports: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Recent", isDirectory: true)
    }

    static func folders(in root: URL = imports) -> [URL] {
        let urls = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        return (urls ?? []).filter { $0.pathExtension == "draft" }.sorted { $0.path < $1.path }
    }

    static func read(_ url: URL) throws -> Recent {
        let file = url.appendingPathComponent(manifest)
        if url.pathExtension == "ready", !FileManager.default.fileExists(atPath: file.path) {
            let timestamp = Double(url.deletingPathExtension().lastPathComponent)
            let date = timestamp.map(Date.init(timeIntervalSince1970:))
                ?? (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            return Recent(id: url, state: State(created: date, kind: .recording))
        }
        let state = try PropertyListDecoder().decode(State.self, from: Data(contentsOf: file))
        return Recent(id: url, state: state)
    }

    func write() throws {
        let data = try PropertyListEncoder().encode(state)
        try data.write(to: id.appendingPathComponent(Self.manifest), options: .atomic)
    }

    func delete() throws {
        try FileManager.default.removeItem(at: id)
    }

    // Publish only after both the assets and metadata are durable.
    @concurrent static func store(_ source: Source, in root: URL = imports) async throws -> Recent {
        if case .recording(let url) = source { return try read(url) }
        let fm = FileManager.default
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let final = folder.appendingPathExtension("draft")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            var staging = folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try staging.setResourceValues(values)
            let kind: Kind
            switch source {
            case .photos(let images, let direction):
                kind = .photos(images.count, direction)
                for (index, data) in images.enumerated() {
                    try data.write(to: folder.appendingPathComponent("image-\(index)"))
                }
            case .webPage(let data):
                kind = .webPage
                try data.write(to: folder.appendingPathComponent("web-page.png"))
            case .movie(let url):
                let name = "video." + url.pathExtension
                try fm.copyItem(at: url, to: folder.appendingPathComponent(name))
                kind = .movie(name)
            case .recording: throw StitchError.unreadable
            }
            let state = State(created: Date(), kind: kind)
            try Recent(id: folder, state: state).write()
            try fm.moveItem(at: folder, to: final)
            return Recent(id: final, state: state)
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    @concurrent func restore() async throws -> Source {
        switch state.kind {
        case .recording: return .recording(id)
        case .webPage: return .webPage(try Data(contentsOf: id.appendingPathComponent("web-page.png"), options: .mappedIfSafe))
        case .movie(let name): return .movie(id.appendingPathComponent(name))
        case .photos(let count, let direction):
            let images = try (0..<count).map {
                try Data(contentsOf: id.appendingPathComponent("image-\($0)"), options: .mappedIfSafe)
            }
            return .photos(images, direction: direction)
        }
    }
}
