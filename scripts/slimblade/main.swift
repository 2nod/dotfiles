import AppKit
import IOKit.hid

let trace = CommandLine.arguments.contains("--trace")
func report(_ text: String) {
    if trace { print(text); fflush(stdout) }
}
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

if !AXIsProcessTrusted() {
    let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    print("Waiting for Accessibility"); fflush(stdout)
    let deadline = Date(timeIntervalSinceNow: 600)
    while !AXIsProcessTrusted() && Date() < deadline {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
    }
}

let manager = IOHIDManagerCreate(nil, 0)
// The wired and receiver interfaces may appear at the same time.
let devices = [0x80d6, 0x80d7].map {
    [kIOHIDVendorIDKey: 0x047d, kIOHIDProductIDKey: $0,
     kIOHIDDeviceUsagePageKey: 1, kIOHIDDeviceUsageKey: 2]
}
IOHIDManagerSetDeviceMatchingMultiple(manager, devices as CFArray)
let navigationApps = ["com.apple.finder", "com.apple.Safari", "com.google.Chrome",
                      "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser"]

var gesture: Gesture?
var source: IOHIDDevice?
var timeout: Timer?
var anchor: CGPoint?
var cursorTimer: Timer?

func restoreCursor() {
    // Warps round to display coordinates. Avoid repeatedly correcting subpoint jitter.
    guard let anchor, let pos = CGEvent(source: nil)?.location,
          max(abs(pos.x - anchor.x), abs(pos.y - anchor.y)) >= 1 else { return }
    CGWarpMouseCursorPosition(anchor)
}

// Suppress cursor motion only during a gesture. This tap never receives keys.
// Disabling the tap queues a notification, which can arrive after the next press.
func makeTap() -> CFMachPort {
    guard let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap,
        options: .defaultTap, eventsOfInterest: 1 << CGEventType.mouseMoved.rawValue,
        callback: { _, type, event, _ in
            if type == .mouseMoved && anchor != nil {
                restoreCursor()
                return nil
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil), CGPreflightPostEventAccess() else {
        fail("Allow SlimBlade Gestures in System Settings > Privacy & Security > Accessibility.")
    }
    return tap
}
let tap = makeTap()

func unlockCursor() {
    cursorTimer?.invalidate()
    restoreCursor()
    anchor = nil
    CGEvent.tapEnable(tap: tap, enable: false)
}

func finish(settle: Bool = false) {
    timeout?.invalidate()
    gesture = nil
    source = nil
    if settle {
        // Ignore residual ball motion while Mission Control starts animating.
        timeout = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { _ in unlockCursor() }
    } else {
        unlockCursor()
    }
}

func button(_ button: Gesture.Button, _ down: Bool, _ device: IOHIDDevice) {
    if !down {
        if source == device && gesture?.button == button {
            finish(settle: gesture?.fired == true)
        }
        return
    }
    guard gesture == nil else { return }
    timeout?.invalidate()
    cursorTimer?.invalidate()
    source = device
    gesture = Gesture(button)
    anchor = CGEvent(source: nil)?.location
    // The window server can move the cursor before the mouse event reaches us.
    cursorTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { _ in restoreCursor() }
    CGEvent.tapEnable(tap: tap, enable: true)
    // A radio disconnect can lose a button-up without removing the USB receiver.
    timeout = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { _ in finish() }
    report("press \(button)")
}

finish()
CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, _, _, device in
    if source == device { finish() }
}, nil)
IOHIDManagerRegisterInputValueCallback(manager, { _, _, _, value in
    let element = IOHIDValueGetElement(value)
    let device = IOHIDElementGetDevice(element)
    let usage = IOHIDElementGetUsage(element)
    let page = IOHIDElementGetUsagePage(element)
    let v = IOHIDValueGetIntegerValue(value)
    if page == 9, let id = Gesture.Button(rawValue: usage) {
        button(id, v != 0, device)
    } else if page == 1, source == device, usage == 48 || usage == 49,
              let action = gesture?.move(dx: usage == 48 ? v : 0, dy: usage == 49 ? v : 0) {
        if action == .back || action == .forward {
            guard let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                  navigationApps.contains(app) else { return }
        }
        // Keep the disconnect fail-safe, even for a long series of swipes.
        timeout?.fireDate = Date(timeIntervalSinceNow: 8)
        report("gesture \(action)")
        restoreCursor()
        action.send()
    }
}, nil)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else {
    fail("Cannot open SlimBlade Pro. Check Input Monitoring permissions.")
}
#if HARDWARE_TEST
testCursor()
#else
print("Ready")
fflush(stdout)
CFRunLoopRun()
#endif
