import Testing
@testable import ScrollSeeCore

@Test func pauseResumeAndIdleNoise() {
    var gate = CaptureMotion()
    var frame = [UInt8](repeating: 240, count: CaptureMotion.width * CaptureMotion.height)
    func writes(_ time: Double) -> Bool { gate.shouldWrite(frame, at: time) }
    #expect(writes(10))
    #expect(!writes(11))
    #expect(!gate.paused)
    frame[0] = 1
    #expect(writes(11.99))
    for y in 0..<192 {
        for x in 0..<48 where y < 20 || x > 42 || (y > 88 && y < 99) {
            frame[y * 48 + x] = 45
        }
    }
    #expect(!writes(12))
    #expect(gate.paused)
    #expect(!writes(110))
    for y in stride(from: 30, to: 155, by: 10) {
        for x in 8..<22 { frame[y * 48 + x] = 24 }
    }
    #expect(writes(111))
    #expect(!gate.paused)
    #expect(!writes(113))
    #expect(writes(0))
}
