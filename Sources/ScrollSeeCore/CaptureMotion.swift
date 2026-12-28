import Foundation

/// Compare with the last moving page, so gradual scrolls accumulate even at low speeds.
struct CaptureMotion {
    static let width = 48
    static let height = 192
    private var reference: [UInt8] = []
    private var lastMovement = -Double.infinity
    private(set) var paused = false

    mutating func shouldWrite(_ sample: [UInt8], at seconds: Double) -> Bool {
        guard seconds.isFinite, sample.count == Self.width * Self.height else { return false }
        if reference.isEmpty || seconds < lastMovement || moved(sample) {
            reference = sample
            lastMovement = seconds
            paused = false
            return true
        }
        paused = seconds - lastMovement >= 2
        // Avoid a sequence of identical JPEGs for a recording that never scrolls.
        return !paused && sample != reference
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
