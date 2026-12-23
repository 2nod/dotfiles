import AppKit
import IOKit.hid

// Opt-in test with a real receiver. Move the pointer deliberately but send no keys.
func testCursor() {
    guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>,
          !devices.isEmpty, let start = CGEvent(source: nil)?.location else {
        fail("Connect a SlimBlade Pro first.")
    }
    let offset = CGPoint(x: start.x + (start.x > 50 ? -18 : 18), y: start.y)
    for device in devices {
        for _ in 0..<3 {
            button(.upperRight, true, device)
            CFRunLoopRunInMode(.defaultMode, 0.04, false)
            precondition(gesture?.move(dx: 1, dy: -1019, at: 0) == .up)
            precondition(gesture?.move(dx: -800, dy: 10, at: 0.02) == nil)
            precondition(gesture?.move(dx: -350, dy: 10, at: 0.5) == .left)
            precondition(gesture?.move(dx: 350, dy: 10, at: 1) == .right)
            precondition(gesture?.move(dx: 1, dy: 350, at: 1.5) == .down)
            precondition(gesture?.move(dx: 0, dy: -300, at: 2) == .up)
            for release in [false, true] {
                if release { button(.upperRight, false, device) }
                CGWarpMouseCursorPosition(offset)
                CFRunLoopRunInMode(.defaultMode, 0.05, false)
                let current = CGEvent(source: nil)!.location
                precondition(abs(current.x - start.x) < 1 && abs(current.y - start.y) < 1)
            }
            CFRunLoopRunInMode(.defaultMode, 0.16, false)
            precondition(gesture == nil && anchor == nil && !CGEvent.tapIsEnabled(tap: tap))
        }
    }
    print("Cursor lock and release passed for \(devices.count) interfaces")
}
