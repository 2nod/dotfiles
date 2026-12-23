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
        // A second roll must work with the same button-down, on either side.
        for dx in [-250, 250] {
            let side: Gesture.Action = dx < 0 ? .left : .right
            let opposite: Gesture.Action = dx < 0 ? .right : .left
            var held = Gesture(.upperRight)
            precondition(held.move(dx: 0, dy: -500, at: 0) == .up)
            precondition(held.move(dx: dx, dy: 0, at: 0.5) == side)
            precondition(held.move(dx: dx, dy: 0, at: 1) == side)
            precondition(held.move(dx: -dx, dy: 0, at: 1.5) == opposite)

            var horizontal = Gesture(.upperRight)
            precondition(horizontal.move(dx: dx, dy: 0, at: 0) == side)
            // A single spin must not skip multiple Spaces. Reversal needs no pause.
            for t in 1...30 {
                precondition(horizontal.move(dx: dx, dy: 0, at: Double(t) / 50) == nil)
            }
            precondition(horizontal.move(dx: -dx, dy: 0, at: 0.62) == opposite)
            precondition(horizontal.move(dx: -dx, dy: 0, at: 1.12) == opposite)
        }
        var held = Gesture(.upperRight)
        precondition(held.move(dx: 0, dy: -500, at: 0) == .up)
        precondition(held.move(dx: 900, dy: 0, at: 0.04) == nil)
        precondition(held.move(dx: 0, dy: -600, at: 0.5) == nil)
        precondition(held.move(dx: 130, dy: 0, at: 0.55) == nil)
        precondition(held.move(dx: 130, dy: 0, at: 1.1) == nil)
        precondition(held.move(dx: 60, dy: 0, at: 1.12) == .right)
        var history = Gesture(.upperLeft)
        precondition(history.move(dx: 300, dy: 0, at: 0) == .forward)
        precondition(history.move(dx: -300, dy: 0, at: 1) == nil)
        print("All six gestures, held rolls and keyboard events passed")
    }
}
