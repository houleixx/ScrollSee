import Foundation

/// Compare with the last moving page, so gradual scrolls accumulate even at low speeds.
struct CaptureMotion {
    static let width = 48
    static let height = 192
    private var reference: [UInt8] = []
    private var lastMovement = -Double.infinity
    private(set) var paused = false
    private(set) var scrolled = false
    private var displacement = 0
    private var run = 0
    private var lastShift = 0
    static let idleSeconds: TimeInterval = 2
    private(set) var sceneChanged = false
    private(set) var confirmed = false
    var shouldRestartDeadline: Bool { confirmed && scrolled }

    mutating func shouldWrite(_ sample: [UInt8], at seconds: Double) -> Bool {
        scrolled = false
        sceneChanged = false
        guard seconds.isFinite, sample.count == Self.width * Self.height else { return false }
        if reference.isEmpty || seconds < lastMovement || moved(sample) {
            if !reference.isEmpty, seconds >= lastMovement, let shift = verticalShift(sample) {
                scrolled = true
                displacement += shift
                // A few rows of movement are common while dismissing the system picker.
                // Accumulate slow swipes, without counting a bounce in the opposite direction.
                run = lastShift * shift > 0 ? run + 1 : 1
                lastShift = shift
                if abs(displacement) >= Self.height / 24 || (run >= 3 && abs(displacement) >= 5) {
                    confirmed = true
                }
            } else if !reference.isEmpty && (seconds < lastMovement || sceneReplaced(sample)) {
                sceneChanged = true
                displacement = 0
                run = 0
                // A fast flick or a large refresh can look like a new scene.
                // Keep the existing deadline until another scroll extends it.
            }
            reference = sample
            lastMovement = seconds
            paused = false
            return true
        }
        paused = seconds - lastMovement >= Self.idleSeconds
        // Avoid a sequence of identical frames for a recording that never scrolls.
        return !paused && sample != reference
    }

    private func sceneReplaced(_ sample: [UInt8]) -> Bool {
        var changed = 0
        for y in stride(from: 24, to: 168, by: 4) {
            for x in stride(from: 8, to: 40, by: 4) {
                let i = y * Self.width + x
                if abs(Int(sample[i]) - Int(reference[i])) > 32 { changed += 1 }
            }
        }
        return changed > 96
    }

    // A page change or the dismissal of Control Centre should not start the countdown.
    // Search both scroll directions and compare each shift with the stationary error.
    private func verticalShift(_ sample: [UInt8]) -> Int? {
        // A smooth page can match several nearby offsets. Taking the first
        // acceptable one underestimates a short swipe and never arms the timer.
        var best: (shift: Int, error: Double)?
        for distance in 1...104 {
            for shift in [distance, -distance] {
                let lower = max(24, 24 - shift)
                let upper = min(168, 168 - shift)
                var stationary = 0, aligned = 0, detail = 0
                for y in stride(from: lower, to: upper, by: 2) {
                    for x in stride(from: 8, to: 41, by: 4) {
                        let i = y * Self.width + x
                        let value = Int(sample[i])
                        stationary += min(64, abs(value - Int(reference[i])))
                        aligned += min(64, abs(value - Int(reference[i + shift * Self.width])))
                        detail += min(64, abs(value - Int(sample[i + 2])))
                    }
                }
                let span = upper - lower
                if stationary > span * 4 && aligned < span * 45 && aligned * 4 < stationary * 3 &&
                    (detail > span * 3 || aligned < span * 2) {
                    if aligned == 0 { return shift }
                    let error = Double(aligned) / Double(span)
                    if error < (best?.error ?? .infinity) { best = (shift, error) }
                }
            }
        }
        return best?.shift
    }

    private func moved(_ sample: [UInt8]) -> Bool {
        // Ignore status/navigation bars, the home indicator and floating edge controls.
        var bands = 0
        var rows = 0
        for y in 24..<168 {
            var differences = 0
            for x in 7..<41 {
                let i = y * Self.width + x
                if abs(Int(sample[i]) - Int(reference[i])) >= 10 { differences += 1 }
            }
            if differences >= 3 {
                bands |= 1 << ((y - 24) / 18)
                rows += 1
                if rows >= 6 && bands.nonzeroBitCount >= 3 { return true }
            }
        }
        return false
    }
}

/// All access, including the final frame write and manual finish, runs on this queue.
/// ReplayKit may stop delivering buffers entirely when the display is static.
final class CaptureDeadline {
    let queue = DispatchQueue(label: "ScrollSee.capture", qos: .userInitiated)
    private var pending: DispatchWorkItem?

    static func remaining(since frame: DispatchTime, now: DispatchTime = .now()) -> TimeInterval {
        let elapsed = now.uptimeNanoseconds - min(now.uptimeNanoseconds, frame.uptimeNanoseconds)
        return max(0, CaptureMotion.idleSeconds - Double(elapsed) / 1_000_000_000)
    }

    func restart(after delay: TimeInterval = CaptureMotion.idleSeconds, action: @escaping () -> Void) {
        dispatchPrecondition(condition: .onQueue(queue))
        cancel()
        let item = DispatchWorkItem(block: action)
        pending = item
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func cancel() {
        dispatchPrecondition(condition: .onQueue(queue))
        pending?.cancel()
        pending = nil
    }
}
