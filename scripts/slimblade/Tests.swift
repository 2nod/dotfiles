import CoreGraphics

@main
enum Tests {
    static func main() {
        let cases: [(Gesture.Button, Int, Int, Gesture.Action, Int64)] = [
            (.upperRight, 635, -81, .right, 124),
            (.upperRight, -635, 81, .left, 123),
            (.upperRight, 1, -1019, .up, 126),
            (.upperRight, 0, 300, .down, 125),
            (.upperLeft, -250, 23, .back, 33),
            (.upperLeft, 250, -23, .forward, 30),
        ]
        for (button, dx, dy, expected, code) in cases {
            var gesture = Gesture(button)
            precondition(gesture.move(dx: 0, dy: 0) == nil)
            precondition(gesture.move(dx: dx, dy: dy) == expected)
            precondition(gesture.move(dx: -dx * 2, dy: -dy * 2) == nil)
            // Keep CGEvent's arrow flags. macOS ignores Control alone on these keys.
            var events: [CGEvent] = []
            expected.send { events.append($0) }
            precondition(events.map(\.type) == [.keyDown, .keyUp])
            for event in events {
                precondition(event.getIntegerValueField(.keyboardEventKeycode) == code)
                if button == .upperRight {
                    precondition(event.flags.contains([.maskControl, .maskNumericPad, .maskSecondaryFn]))
                } else {
                    precondition(event.flags.contains(.maskCommand))
                }
            }
        }
        var left = Gesture(.upperLeft)
        precondition(left.move(dx: 10, dy: 190) == nil)
        precondition(left.move(dx: 900, dy: 0) == nil)
        var right = Gesture(.upperRight)
        for _ in 0..<20 {
            precondition(right.move(dx: 20, dy: -30) == nil)
            precondition(right.move(dx: -20, dy: 30) == nil)
        }
        precondition(right.move(dx: 170, dy: 170) == nil)
        precondition(right.move(dx: 20, dy: 20) == nil)
        precondition(right.move(dx: 60, dy: 0) == .right)
        // Check all 16 transitions without releasing the upper-right button.
        let rolls: [(Int, Int, Gesture.Action)] = [
            (-250, 0, .left), (250, 0, .right), (0, -250, .up), (0, 250, .down)
        ]
        for (dx, dy, first) in rolls {
            for (nextX, nextY, second) in rolls {
                var held = Gesture(.upperRight)
                precondition(held.move(dx: dx, dy: dy, at: 0) == first)
                // A single uninterrupted roll must never fire twice.
                for tick in 1...30 {
                    precondition(held.move(dx: dx, dy: dy, at: Double(tick) / 50) == nil)
                }
                let nextTime = first == second ? 0.8 : 0.62
                precondition(held.move(dx: nextX, dy: nextY, at: nextTime) == second)
            }
        }
        var held = Gesture(.upperRight)
        precondition(held.move(dx: 0, dy: -500, at: 0) == .up)
        precondition(held.move(dx: 900, dy: 0, at: 0.04) == nil)
        precondition(held.move(dx: 0, dy: -600, at: 0.5) == .up)
        precondition(held.move(dx: 130, dy: 0, at: 0.9) == nil)
        precondition(held.move(dx: 130, dy: 0, at: 1.1) == nil)
        precondition(held.move(dx: 60, dy: 0, at: 1.12) == .right)
        precondition(held.move(dx: 0, dy: 220, at: 1.6) == .down)
        precondition(held.move(dx: 0, dy: -240, at: 2.1) == .up)
        precondition(held.move(dx: -250, dy: 0, at: 2.6) == .left)
        var history = Gesture(.upperLeft)
        precondition(history.move(dx: 300, dy: 0, at: 0) == .forward)
        precondition(history.move(dx: -300, dy: 0, at: 1) == nil)
        print("All six gestures, 16 held transitions and keyboard events passed")
    }
}
