import Foundation

struct Gesture {
    enum Button: UInt32 { case upperLeft = 3, upperRight = 4 }
    enum Action { case left, right, up, down, back, forward }
    let button: Button
    private var x = 0
    private var y = 0
    private var firedAt: TimeInterval?
    private var lastMotion: TimeInterval?
    private var lastSide: Action?
    var fired: Bool { firedAt != nil }

    init(_ button: Button) { self.button = button }

    // Accumulate raw counts, independent of macOS pointer acceleration.
    mutating func move(dx: Int, dy: Int, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Action? {
        guard dx != 0 || dy != 0 else { return nil }
        defer { lastMotion = now }
        if let firedAt {
            guard button == .upperRight else { return nil }
            // A pause starts a fresh stroke. Otherwise allow reversing but
            // never turn the tail of a single spin into another Space switch.
            if let lastMotion, now - lastMotion >= 0.10 {
                x = 0
                lastSide = nil
            }
            guard now - firedAt >= 0.30 else { return nil }
            x += dx
            if lastSide == .right { x = min(0, x) }
            if lastSide == .left { x = max(0, x) }
            guard abs(x) >= 180 else { return nil }
        } else {
            x += dx
            y += dy
            let major = max(abs(x), abs(y))
            guard major >= 180, major * 4 >= min(abs(x), abs(y)) * 5 else { return nil }
        }

        firedAt = now
        defer { x = 0; y = 0 }
        if button == .upperLeft {
            guard abs(x) > abs(y) else { return nil }
            return x > 0 ? .forward : .back
        }
        if abs(x) > abs(y) {
            lastSide = x > 0 ? .right : .left
            return lastSide
        }
        return y > 0 ? .down : .up
    }
}
