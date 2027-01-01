import CoreGraphics
import ImageIO
import Foundation
import UniformTypeIdentifiers

struct Mark: Codable, Equatable, Sendable {
    let rect: CGRect
    let hide: Bool
}

struct Watermark: Codable, Equatable, Sendable {
    enum Ink: String, CaseIterable, Codable, Sendable {
        case teal, white, black, mint, red
        var title: String {
            switch self {
            case .teal: tr("深青绿（推荐）")
            case .white: tr("白色")
            case .black: tr("黑色")
            case .mint: tr("薄荷绿")
            case .red: tr("红色")
            }
        }
    }

    enum Position: String, CaseIterable, Codable, Sendable {
        case topLeft, topRight, center, bottomLeft, bottomRight
        var title: String {
            switch self {
            case .topLeft: tr("左上")
            case .topRight: tr("右上")
            case .center: tr("居中")
            case .bottomLeft: tr("左下")
            case .bottomRight: tr("右下")
            }
        }
    }

    struct RGB: Codable, Equatable, Sendable {
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat

        init?(_ color: CGColor) {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let values = color.converted(to: space, intent: .defaultIntent, options: nil)?.components,
                  values.count >= 3 else { return nil }
            red = values[0]
            green = values[1]
            blue = values[2]
        }

        var needsLightOutline: Bool { 0.299 * red + 0.587 * green + 0.114 * blue < 0.5 }
    }

    var text = "ScrollSee"
    var ink = Ink.teal
    var customColor: RGB?

    mutating func select(_ preset: Ink) {
        ink = preset
        customColor = nil
    }

    var needsLightOutline: Bool {
        customColor?.needsLightOutline ?? (ink == .black || ink == .teal || ink == .red)
    }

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

    enum SaveStatus: Sendable {
        case draft, edited, saved
    }

    struct State: Codable, Sendable {
        let created: Date
        let kind: Kind
        var edits = Edits()
        var redo = [Mark]()
        var saved: Edits?
        var thumbnail: Data?

        var status: SaveStatus {
            if let saved { return saved == edits ? .saved : .edited }
            return edits == Edits() ? .draft : .edited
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
        evictMemory()
        Self.diskQueue.async { try? FileManager.default.removeItem(at: diskFolder) }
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

    // Export immutable sources only, never the edited image or the project manifest.
    // The caller owns the unique temporary directory and removes it after sharing.
    @concurrent func exportOriginals(to folder: URL) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        switch state.kind {
        case .movie(let name):
            let output = folder.appendingPathComponent("ScrollSee-original." + URL(fileURLWithPath: name).pathExtension)
            try fm.copyItem(at: id.appendingPathComponent(name), to: output)
            return output
        case .webPage:
            let output = folder.appendingPathComponent("ScrollSee-original.png")
            try fm.copyItem(at: id.appendingPathComponent("web-page.png"), to: output)
            return output
        case .recording, .photos:
            let files: [(URL, String)]
            switch state.kind {
            case .recording:
                files = try fm.contentsOfDirectory(at: id, includingPropertiesForKeys: [.isRegularFileKey])
                    .filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }
                    .map { ($0, $0.lastPathComponent) }
            case .photos(let count, _):
                files = (0..<count).map { index in
                    let url = id.appendingPathComponent("image-\(index)")
                    let ext = CGImageSourceCreateWithURL(url as CFURL, nil)
                        .flatMap { CGImageSourceGetType($0) }
                        .flatMap { UTType($0 as String)?.preferredFilenameExtension } ?? "image"
                    return (url, String(format: "%04d", index) + "." + ext)
                }
            default: throw StitchError.unreadable
            }
            guard !files.isEmpty else { throw StitchError.unreadable }
            let output = folder.appendingPathComponent("ScrollSee-originals.zip")
            try Self.writeOriginalZIP(files, to: output)
            return output
        }
    }

    // PNG/JPEG are already compressed. A stored ZIP preserves exact bytes, avoids
    // a dependency, and holds at most one frame in memory. ZIP32 limits are checked.
    private static func writeOriginalZIP(_ files: [(URL, String)], to output: URL) throws {
        guard files.count <= Int(UInt16.max),
              FileManager.default.createFile(atPath: output.path, contents: nil) else { throw StitchError.limit }
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        var central = Data()
        var offset: UInt64 = 0
        let limit = UInt64(UInt32.max)
        let crcTable: [UInt32] = (0..<256).map { index in
            var value = UInt32(index)
            for _ in 0..<8 { value = (value & 1 == 1 ? 0xedb88320 : 0) ^ (value >> 1) }
            return value
        }
        for (url, name) in files {
            try Task.checkCancellation()
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw StitchError.unreadable
            }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let filename = Data(name.utf8)
            guard UInt64(data.count) < limit, filename.count <= Int(UInt16.max),
                  offset + UInt64(30 + filename.count + data.count) < limit else { throw StitchError.limit }
            var crc = UInt32.max
            for byte in data { crc = crcTable[Int((crc ^ UInt32(byte)) & 255)] ^ (crc >> 8) }
            crc ^= UInt32.max
            let size = UInt32(data.count), length = UInt16(filename.count)
            var local = Data()
            local.zipAppend(UInt32(0x04034b50))
            local.zipAppend(UInt16(20)); local.zipAppend(UInt16(0x0800)); local.zipAppend(UInt16(0))
            local.zipAppend(UInt16(0)); local.zipAppend(UInt16(33))
            local.zipAppend(crc); local.zipAppend(size); local.zipAppend(size)
            local.zipAppend(length); local.zipAppend(UInt16(0)); local.append(filename)
            var entry = Data()
            entry.zipAppend(UInt32(0x02014b50))
            entry.zipAppend(UInt16(20)); entry.zipAppend(UInt16(20)); entry.zipAppend(UInt16(0x0800))
            entry.zipAppend(UInt16(0)); entry.zipAppend(UInt16(0)); entry.zipAppend(UInt16(33))
            entry.zipAppend(crc); entry.zipAppend(size); entry.zipAppend(size)
            entry.zipAppend(length); entry.zipAppend(UInt16(0)); entry.zipAppend(UInt16(0))
            entry.zipAppend(UInt16(0)); entry.zipAppend(UInt16(0)); entry.zipAppend(UInt32(0))
            entry.zipAppend(UInt32(offset)); entry.append(filename)
            central.append(entry)
            try handle.write(contentsOf: local); try handle.write(contentsOf: data)
            offset += UInt64(local.count + data.count)
        }
        guard offset + UInt64(central.count + 22) < limit else { throw StitchError.limit }
        try handle.write(contentsOf: central)
        var end = Data()
        end.zipAppend(UInt32(0x06054b50)); end.zipAppend(UInt16(0)); end.zipAppend(UInt16(0))
        end.zipAppend(UInt16(files.count)); end.zipAppend(UInt16(files.count))
        end.zipAppend(UInt32(central.count)); end.zipAppend(UInt32(offset)); end.zipAppend(UInt16(0))
        try handle.write(contentsOf: end)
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

// Each project owns immutable source files. Crop, marks and decoration are
// applied by the editor, so only cleanup and seam cuts affect this base image.
extension Recent {
    final class Base: Sendable {
        let image: CGImage
        let strip: PhotoStrip?
        let skipped: Int
        let reviewRows: [Int]
        let cleanup: Cleanup
        let cuts: [Range<Int>]?

        init(image: CGImage, strip: PhotoStrip?, skipped: Int, reviewRows: [Int],
             cleanup: Cleanup, cuts: [Range<Int>]?) {
            self.image = image
            self.strip = strip
            self.skipped = skipped
            self.reviewRows = reviewRows
            self.cleanup = cleanup
            self.cuts = cuts
        }
    }

    // NSCache synchronizes lookups, insertion and eviction. Entries are immutable.
    private final class BaseCache: NSCache<NSString, Base>, @unchecked Sendable {}
    private static let bases: BaseCache = {
        let cache = BaseCache()
        cache.countLimit = 3
        cache.totalCostLimit = 120 * 1024 * 1024
        return cache
    }()

    func cachedBase(cleanup: Cleanup, cuts: [Range<Int>]?) -> Base? {
        guard let base = Self.bases.object(forKey: id.path as NSString),
              base.cleanup == cleanup, base.cuts == cuts else { return nil }
        return base
    }

    func evictMemory() {
        Self.bases.removeObject(forKey: id.path as NSString)
    }

    func remember(_ base: Base) {
        cacheInMemory(base)
        // Never queue up a backlog of strongly retained full-resolution images.
        guard needsDiskCache else { return }
        Self.diskQueue.async { [weak base] in
            guard let base, FileManager.default.fileExists(atPath: id.path) else { return }
            try? persist(base)
        }
    }

    private func cacheInMemory(_ base: Base) {
        let cost = (base.strip?.images ?? []).reduce(base.image.bytesPerRow * base.image.height) {
            $0 + $1.bytesPerRow * $1.height
        }
        Self.bases.setObject(base, forKey: id.path as NSString, cost: cost)
    }

    @concurrent func renderBase(cleanup: Cleanup, cuts: [Range<Int>]?) async throws -> Base {
        if let base = cachedBase(cleanup: cleanup, cuts: cuts) { return base }
        if needsDiskCache, let cached = await diskBase(cleanup: cleanup, cuts: cuts) {
            try Task.checkCancellation()
            cacheInMemory(cached)
            return cached
        }
        try Task.checkCancellation()
        let source = try await restore()
        let base: Base
        if case .photos(let inputs, let direction) = source {
            let strip = try await PhotoStrip.prepare(inputs, direction: direction, cleanup: cleanup, cutCount: cuts?.count)
            let image = try await strip.compose(cuts ?? strip.automatic)
            base = Base(image: image, strip: strip, skipped: strip.unmatched, reviewRows: [],
                        cleanup: cleanup, cuts: cuts)
        } else {
            let (image, skipped, rows) = try await source.renderForReview(cleanup)
            base = Base(image: image, strip: nil, skipped: skipped, reviewRows: rows,
                        cleanup: cleanup, cuts: cuts)
        }
        try Task.checkCancellation()
        remember(base)
        return base
    }
}

// The immutable project is the source of truth. Bump the version when stitching changes.
extension Recent {
    private var needsDiskCache: Bool {
        // The original web PNG already is the finished image.
        if case .webPage = state.kind { return false }
        return true
    }

    private static let diskQueue = DispatchQueue(label: "ScrollSee.Recent.disk", qos: .utility)
    private static var cacheRoot: URL { URL.cachesDirectory.appending(path: "ScrollSeeBases") }
    var diskFolder: URL { Self.cacheRoot.appending(path: id.lastPathComponent) }

    private static let baseVersion = 6

    private struct Index: Codable {
        let version: Int
        let cleanup: Cleanup
        let cuts: [Range<Int>]?
        let skipped: Int
        let reviewRows: [Int]
        let automatic: [Range<Int>]?
        let duplicates: Int
        let bytes: Int
    }

    private func persist(_ base: Base) throws {
        let fm = FileManager.default
        let folder = diskFolder
        // All access is serialized. Publish the index last so interrupted writes are misses.
        if fm.fileExists(atPath: folder.path) { try fm.removeItem(at: folder) }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            var bytes = 0
            for (i, image) in ([base.image] + (base.strip?.images ?? [])).enumerated() {
                try autoreleasepool {
                    let file = folder.appending(path: "\(i).png")
                    guard let dest = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)
                    else { throw StitchError.unreadable }
                    CGImageDestinationAddImage(dest, image, nil)
                    guard CGImageDestinationFinalize(dest) else { throw StitchError.unreadable }
                    bytes += try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                }
            }
            let index = Index(version: Self.baseVersion, cleanup: base.cleanup, cuts: base.cuts, skipped: base.skipped,
                              reviewRows: base.reviewRows, automatic: base.strip?.automatic,
                              duplicates: base.strip?.duplicates ?? 0, bytes: bytes)
            try PropertyListEncoder().encode(index).write(to: folder.appending(path: "index"), options: .atomic)
            Self.trimDisk()
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    private static func index(in folder: URL) throws -> Index {
        try PropertyListDecoder().decode(Index.self, from: Data(contentsOf: folder.appending(path: "index")))
    }

    private static func trimDisk() {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        var remaining = 300 * 1024 * 1024
        for folder in folders.sorted(by: { date($0) > date($1) }) {
            guard let entry = try? index(in: folder), entry.version == Self.baseVersion, (0...remaining).contains(entry.bytes) else {
                try? fm.removeItem(at: folder)
                continue
            }
            remaining -= entry.bytes
        }
    }

    func diskBase(cleanup: Cleanup, cuts: [Range<Int>]?) async -> Base? {
        await withCheckedContinuation { continuation in
            Self.diskQueue.async {
                continuation.resume(returning: try? readBase(cleanup: cleanup, cuts: cuts))
            }
        }
    }

    private func readBase(cleanup: Cleanup, cuts: [Range<Int>]?) throws -> Base? {
        let folder = diskFolder
        let entry = try Self.index(in: folder)
        guard entry.version == Self.baseVersion, entry.cleanup == cleanup, entry.cuts == cuts else { return nil }
        func image(_ i: Int) throws -> CGImage {
            let file = folder.appending(path: "\(i).png")
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                  CGImageSourceGetStatus(source) == .statusComplete,
                  let result = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw StitchError.unreadable }
            return result
        }
        var strip: PhotoStrip?
        if case .photos(let count, let direction) = state.kind {
            guard let ranges = entry.automatic, !ranges.isEmpty, ranges.count <= count,
                  entry.duplicates == count - ranges.count else { return nil }
            let images = try ranges.indices.map { try image($0 + 1) }
            strip = PhotoStrip(direction: direction, images: images, automatic: ranges,
                               unmatched: entry.skipped, duplicates: entry.duplicates)
        }
        let result = try image(0)
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
        return Base(image: result, strip: strip, skipped: entry.skipped, reviewRows: entry.reviewRows,
                    cleanup: cleanup, cuts: cuts)
    }
}

private extension Data {
    mutating func zipAppend<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
