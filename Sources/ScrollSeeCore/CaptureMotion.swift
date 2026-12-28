import Foundation

/// Compare with the last moving page, so gradual scrolls accumulate even at low speeds.
struct CaptureMotion {
    static let width = 48
    static let height = 192
    private var reference: [UInt8] = []
    private var lastMovement = -Double.infinity
    private(set) var paused = false
    private(set) var scrolled = false

    mutating func shouldWrite(_ sample: [UInt8], at seconds: Double) -> Bool {
        scrolled = false
        guard seconds.isFinite, sample.count == Self.width * Self.height else { return false }
        if reference.isEmpty || seconds < lastMovement || moved(sample) {
            scrolled = !reference.isEmpty && seconds >= lastMovement && verticallyAligned(sample)
            reference = sample
            lastMovement = seconds
            paused = false
            return true
        }
        paused = seconds - lastMovement >= 2
        // Avoid a sequence of identical JPEGs for a recording that never scrolls.
        return !paused && sample != reference
    }

    // A page change or the dismissal of Control Centre should not start the countdown.
    // Search both scroll directions and compare each shift with the stationary error.
    private func verticallyAligned(_ sample: [UInt8]) -> Bool {
        for distance in 1...86 {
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
                if stationary > span * 4 && aligned * 4 < stationary * 3 &&
                    (detail > span * 3 || aligned < span * 2) { return true }
            }
        }
        return false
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

/// All access, including the final JPEG write and manual finish, runs on this queue.
/// ReplayKit may stop delivering buffers entirely when the display is static.
final class CaptureDeadline {
    let queue = DispatchQueue(label: "ScrollSee.capture", qos: .userInitiated)
    private var pending: DispatchWorkItem?

    func restart(after delay: TimeInterval = 2, action: @escaping () -> Void) {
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
