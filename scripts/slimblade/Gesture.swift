import Foundation

struct Gesture {
    enum Button: UInt32 { case upperLeft = 3, upperRight = 4 }
    enum Action { case left, right, up, down, back, forward }
    let button: Button
    private var x = 0
    private var y = 0
    private var firedAt: TimeInterval?
    private var lastMotion: TimeInterval?
    private var lastDirection: Action?
    var fired: Bool { firedAt != nil }

    init(_ button: Button) { self.button = button }

    // Accumulate raw counts, independent of macOS pointer acceleration.
    mutating func move(dx: Int, dy: Int, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Action? {
        guard dx != 0 || dy != 0 else { return nil }
        defer { lastMotion = now }
        if let firedAt {
            guard button == .upperRight else { return nil }
            if let lastMotion, now - lastMotion >= 0.10 {
                x = 0
                y = 0
                lastDirection = nil
            }
            guard now - firedAt >= 0.30 else { return nil }
        }

        x += dx
        y += dy
        let major = max(abs(x), abs(y))
        guard major >= 180, major * 4 >= min(abs(x), abs(y)) * 5 else { return nil }

        // Discard the tail of a spin in chunks so it cannot accumulate across turns.
        defer { x = 0; y = 0 }
        if button == .upperLeft {
            firedAt = now
            guard abs(x) > abs(y) else { return nil }
            return x > 0 ? .forward : .back
        }

        let direction: Action
        if abs(x) > abs(y) {
            direction = x > 0 ? .right : .left
        } else {
            direction = y > 0 ? .down : .up
        }
        guard direction != lastDirection else { return nil }
        lastDirection = direction
        firedAt = now
        return direction
    }
}
