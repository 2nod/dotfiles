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
        print("All six gestures and keyboard events passed")
    }
}
