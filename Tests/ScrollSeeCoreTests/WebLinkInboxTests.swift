import Foundation
import XCTest
@testable import ScrollSeeCore

final class WebLinkInboxTests: XCTestCase {
    func testValidation() {
        XCTAssertNotNil(WebLinkInbox.validatedURL("https://example.com/a?q=1#section"))
        XCTAssertNotNil(WebLinkInbox.validatedURL("http://example.com"))
        for invalid in ["file:///tmp/file", "javascript:alert(1)", "example.com", "https://", "https://user:password@example.com"] {
            XCTAssertNil(WebLinkInbox.validatedURL(invalid), invalid)
        }
    }

    func testQueueRoundTripAndCorruptEntry() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertNil(WebLinkInbox.take(in: root))
        let first = try XCTUnwrap(URL(string: "https://example.com/first?q=1#part"))
        let second = try XCTUnwrap(URL(string: "https://example.com/second"))
        try WebLinkInbox.enqueue(first, in: root)
        Thread.sleep(forTimeInterval: 0.002)
        try WebLinkInbox.enqueue(second, in: root)
        try Data("not a URL".utf8).write(to: root.appendingPathComponent("WebLinks/000.weburl"))
        XCTAssertEqual(WebLinkInbox.take(in: root), first)
        XCTAssertEqual(WebLinkInbox.take(in: root), second)
        XCTAssertNil(WebLinkInbox.take(in: root))
    }
}
