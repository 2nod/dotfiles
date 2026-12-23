import CoreGraphics

extension Gesture.Action {
    var shortcut: (CGKeyCode, CGEventFlags) {
        switch self {
        case .left:    return (123, .maskControl)
        case .right:   return (124, .maskControl)
        case .down:    return (125, .maskControl)
        case .up:      return (126, .maskControl)
        case .back:    return (33, .maskCommand)
        case .forward: return (30, .maskCommand)
        }
    }

    func send(post: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }) {
        let (code, modifiers) = shortcut
        let source = CGEventSource(stateID: .privateState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        else { return }
        for key in [down, up] {
            key.flags = key.flags.union(modifiers)
            post(key)
        }
    }
}
