struct Gesture {
    enum Button: UInt32 { case upperLeft = 3, upperRight = 4 }
    enum Action { case left, right, up, down, back, forward }
    let button: Button
    private var x = 0
    private var y = 0
    private(set) var fired = false

    init(_ button: Button) { self.button = button }

    // Accumulate raw counts, independent of macOS pointer acceleration.
    mutating func move(dx: Int, dy: Int) -> Action? {
        guard !fired else { return nil }
        x += dx
        y += dy
        let major = max(abs(x), abs(y))
        guard major >= 180, major * 4 >= min(abs(x), abs(y)) * 5 else { return nil }
        fired = true
        if button == .upperLeft {
            guard abs(x) > abs(y) else { return nil }
            return x > 0 ? .forward : .back
        }
        if abs(x) > abs(y) { return x > 0 ? .right : .left }
        return y > 0 ? .down : .up
    }
}
