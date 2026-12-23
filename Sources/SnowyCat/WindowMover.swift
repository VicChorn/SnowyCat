import AppKit
import ApplicationServices

/// Moves other apps' windows by a few points, for pets that nudge windows. Uses the Accessibility
/// API (the same permission as snow-free screenshots); without it, nothing moves.
enum WindowMover {
    static var allowed: Bool { AXIsProcessTrusted() }

    private static var elements: [CGWindowID: (el: AXUIElement, t: TimeInterval)] = [:]

    /// Seconds since the last mouse or keyboard input (no permission needed).
    static var idleSeconds: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Moves the window by (dx, dy) in screen points (y down). Returns false if it couldn't.
    @discardableResult
    static func move(_ w: TrackedWindow, dx: CGFloat, dy: CGFloat) -> Bool {
        guard allowed, let el = element(for: w) else { return false }
        var posRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &posRef) == .success,
              let posValue = posRef, CFGetTypeID(posValue) == AXValueGetTypeID() else { return false }
        var p = CGPoint.zero
        AXValueGetValue(posValue as! AXValue, .cgPoint, &p)
        var np = CGPoint(x: p.x + dx, y: p.y + dy)
        guard let nv = AXValueCreate(.cgPoint, &np) else { return false }
        return AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, nv) == .success
    }

    /// Finds the Accessibility element for a window by its owner and frame (cached briefly).
    private static func element(for w: TrackedWindow) -> AXUIElement? {
        let now = CACurrentMediaTime()
        elements = elements.filter { now - $0.value.t < 20 }
        if let e = elements[w.id] { return e.el }
        let app = AXUIElementCreateApplication(w.pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &ref) == .success,
              let list = ref as? [AXUIElement] else { return nil }
        for el in list {
            var pRef: CFTypeRef?, sRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &pRef) == .success,
                  AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sRef) == .success,
                  let pv = pRef, let sv = sRef else { continue }
            var p = CGPoint.zero, sz = CGSize.zero
            AXValueGetValue(pv as! AXValue, .cgPoint, &p)
            AXValueGetValue(sv as! AXValue, .cgSize, &sz)
            if abs(p.x - w.frame.minX) < 3, abs(p.y - w.frame.minY) < 3, abs(sz.width - w.frame.width) < 3 {
                elements[w.id] = (el, now)
                return el
            }
        }
        return nil
    }
}

/// What pets can see of the desktop: window tops to stand on and windows to nudge.
protocol PetWorld: AnyObject {
    var ledges: [Ledge] { get }
    var appWindows: [TrackedWindow] { get }
    /// A pet is about to push a window: follow it closely, so its snow moves along smoothly.
    func windowWillMove()
}
