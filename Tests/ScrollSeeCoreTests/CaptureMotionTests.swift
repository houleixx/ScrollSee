import Foundation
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


@Test func idleDeadlineFiresWithoutMoreVideoFrames() {
    let clock = CaptureDeadline()
    let finished = DispatchSemaphore(value: 0)
    let stale = DispatchSemaphore(value: 0)
    let start = DispatchTime.now()
    clock.queue.sync {
        clock.restart(after: 0.02) { stale.signal() }
        clock.restart { finished.signal() }
    }
    #expect(finished.wait(timeout: .now() + 4) == .success)
    #expect(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds >= 1_950_000_000)
    #expect(stale.wait(timeout: .now()) == .timedOut)
    clock.queue.sync {
        clock.restart(after: 0.01) { finished.signal() }
        clock.cancel()
    }
    #expect(finished.wait(timeout: .now() + 0.08) == .timedOut)
}

@Test func staticPageAndSceneChangeDoNotArmDeadline() {
    var gate = CaptureMotion()
    let blank = [UInt8](repeating: 210, count: CaptureMotion.width * CaptureMotion.height)
    _ = gate.shouldWrite(blank, at: 0)
    #expect(!gate.scrolled)
    _ = gate.shouldWrite(blank, at: 3)
    #expect(!gate.scrolled)
    _ = gate.shouldWrite(blank.map { _ in 31 }, at: 4)
    #expect(!gate.scrolled)
}

@Test func countdownRequiresTravelAndSurvivesSceneChange() {
    var motion = CaptureMotion()
    func page(_ offset: Int) -> [UInt8] {
        (0..<(48 * 192)).map { i in
            let y = i / 48 + offset
            return UInt8((y * 73 + (i % 48) * y * 13) % 241)
        }
    }
    for (i, offset) in [0, 3, 1, 2, 4, 6, 8, 10].enumerated() {
        _ = motion.shouldWrite(page(offset), at: Double(i) / 5)
        #expect(motion.shouldRestartDeadline == (offset >= 6))
    }
    _ = motion.shouldWrite([UInt8](repeating: 255, count: 48 * 192), at: 2)
    #expect(motion.sceneChanged)
    #expect(!motion.shouldRestartDeadline)
    #expect(motion.confirmed)
    _ = motion.shouldWrite(page(0), at: 3)
    _ = motion.shouldWrite(page(1), at: 3.2)
    #expect(motion.shouldRestartDeadline)
}

@Test func shortSwipeAcrossSmoothContentArmsDeadline() {
    func sample(_ offset: Int) -> [UInt8] {
        (0..<(48 * 192)).map { index in
            let y = index / 48 + offset
            return UInt8(110 + 64 * sin(Double(y) * 0.08) + Double(index % 48))
        }
    }
    var motion = CaptureMotion()
    _ = motion.shouldWrite(sample(0), at: 0)
    _ = motion.shouldWrite(sample(9), at: 0.2)
    #expect(motion.shouldRestartDeadline)
    _ = motion.shouldWrite(sample(9), at: 2.3)
    #expect(motion.paused)
    #expect(!motion.shouldRestartDeadline)
}

@Test func encodingTimeCountsTowardsIdleDeadline() {
    let frame = DispatchTime(uptimeNanoseconds: 1_000_000_000)
    #expect(CaptureDeadline.remaining(since: frame, now: frame) == 2)
    #expect(CaptureDeadline.remaining(since: frame, now: frame + 0.25) == 1.75)
    #expect(CaptureDeadline.remaining(since: frame, now: frame + 3) == 0)
}
