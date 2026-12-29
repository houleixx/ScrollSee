import Foundation
import Testing
@testable import ScrollSeeCore

@Test(arguments: [JoinDirection.vertical, .horizontal])
func reopenEditedImport(direction: JoinDirection) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let data = [Data([12]), Data([17])]
    var item = try await Recent.store(.photos(data, direction: direction), in: root)
    #expect(Recent.folders(in: root).count == 1)
    #expect(item.state.status == .draft)
    let mark = Mark(rect: CGRect(x: 0.1, y: 0.4, width: 0.3, height: 0.12), hide: true)
    item.state.edits = Edits(cleanup: Cleanup(bar: false, homeIndicator: true), cuts: [0..<90, 30..<140],
                             top: 0.1, bottom: 0.08, marks: [mark])
    item.state.redo = [mark]
    item.state.thumbnail = Data([1, 2, 3])
    try item.write()
    let reopened = try Recent.read(item.id)
    #expect(reopened.state.edits == item.state.edits)
    #expect(reopened.state.redo == [mark])
    #expect(reopened.state.thumbnail == item.state.thumbnail)
    #expect(reopened.state.status == .edited)
    guard case .photos(let photos, let order) = try await reopened.restore() else {
        Issue.record("Unexpected source")
        return
    }
    #expect(photos == data && order == direction)
    item.state.saved = item.state.edits
    try item.write()
    #expect(try Recent.read(item.id).state.status == .saved)
    item.state.edits.top = 0.2
    #expect(item.state.status == .edited)
    try item.delete()
    #expect(Recent.folders(in: root).isEmpty)
}

@Test func saveStatusFollowsCurrentEdits() {
    var state = Recent.State(created: Date(), kind: .webPage)
    state.edits.watermark = Watermark()
    #expect(state.status == .edited)
    state.edits = Edits()
    #expect(state.status == .draft)
    state.saved = state.edits
    #expect(state.status == .saved)
    state.edits.top = 0.1
    #expect(state.status == .edited)
    state.edits.top = 0
    #expect(state.status == .saved)
}

@Test func recordingsStayReadableAndMovieDeletionIsIsolated() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let recording = root.appendingPathComponent("123.5.ready")
    try FileManager.default.createDirectory(at: recording, withIntermediateDirectories: true)
    let frame = recording.appendingPathComponent("0000.jpg")
    try Data([3]).write(to: frame)
    var item = try Recent.read(recording)
    #expect(item.state.created.timeIntervalSince1970 == 123.5)
    item.state.edits.top = 0.15
    try item.write()
    #expect(try Recent.read(recording).state.edits.top == 0.15)
    let original = root.appendingPathComponent("original.mov")
    try Data([7]).write(to: original)
    let movie = try await Recent.store(.movie(original), in: root)
    guard case .movie(let copy) = try await movie.restore() else {
        Issue.record("Missing movie")
        return
    }
    #expect(try Data(contentsOf: copy) == Data([7]))
    try movie.delete()
    #expect(FileManager.default.fileExists(atPath: frame.path))
    try item.delete()
    #expect(!FileManager.default.fileExists(atPath: frame.path))
    #expect(try Data(contentsOf: original) == Data([7]))
}
