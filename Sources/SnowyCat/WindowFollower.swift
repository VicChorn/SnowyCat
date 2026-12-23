import AppKit
import QuartzCore

/// Keeps what lies on a moving window glued to it. The window list is too slow to ask for on every
/// frame, so while a window is on the move this asks macOS about that one window only, on every
/// display refresh, and aims slightly ahead to make up for the time a frame takes to reach the screen.
/// It runs only while a window moves.
final class WindowFollower: NSObject {
    private(set) var id: CGWindowID?
    /// The window's top-left corner (global CG coordinates) for the coming frame.
    var onMove: ((CGPoint) -> Void)?
    /// The window came to rest, changed size or went away.
    var onEnd: (() -> Void)?

    private var ids: CFArray?
    private var size = CGSize.zero
    private var last = CGPoint.zero
    private var lastTime: TimeInterval = 0
    private var lastMoved: TimeInterval = 0
    private var velocity = CGVector.zero
    private var link: Any?          // CADisplayLink (macOS 14+)
    private var timer: Timer?

    func follow(_ id: CGWindowID, frame: CGRect, on view: NSView) {
        guard id != self.id else { return }
        stop()
        self.id = id
        var value = UnsafeRawPointer(bitPattern: UInt(id))
        ids = CFArrayCreate(nil, &value, 1, nil)
        size = frame.size
        last = frame.origin
        velocity = .zero
        lastTime = CACurrentMediaTime()
        lastMoved = lastTime
        if #available(macOS 14.0, *) {
            let l = view.displayLink(target: self, selector: #selector(step))
            l.add(to: .main, forMode: .common)
            link = l
        } else {
            let t = Timer(timeInterval: 1.0 / 90, repeats: true) { [weak self] _ in self?.step() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    func stop() {
        if #available(macOS 14.0, *) { (link as? CADisplayLink)?.invalidate() }
        link = nil
        timer?.invalidate(); timer = nil
        id = nil
    }

    private func end() {
        stop()
        onEnd?()
    }

    @objc private func step() {
        guard let ids, let info = (CGWindowListCreateDescriptionFromArray(ids) as? [NSDictionary])?.first,
              let bounds = info[kCGWindowBounds],
              let rect = CGRect(dictionaryRepresentation: bounds as! CFDictionary),
              rect.size == size else { return end() }
        let now = CACurrentMediaTime()
        let dt = max(0.001, now - lastTime)
        lastTime = now
        let dx = rect.minX - last.x, dy = rect.minY - last.y
        last = rect.origin
        if dx != 0 || dy != 0 { lastMoved = now }
        // Mouse moves don't line up with frames, so the speed is averaged over about 25 ms.
        let k = min(1, dt / 0.025)
        velocity.dx += (dx / dt - velocity.dx) * k
        velocity.dy += (dy / dt - velocity.dy) * k
        if now - lastMoved > 0.03 { velocity = .zero }
        if now - lastMoved > 0.4 { return end() }
        let ahead = lead
        onMove?(CGPoint(x: rect.minX + velocity.dx * ahead, y: rect.minY + velocity.dy * ahead))
    }

    /// How far ahead to aim: half a display frame (measured: more overshoots, less trails).
    private var lead: CGFloat {
        if #available(macOS 14.0, *), let l = link as? CADisplayLink { return min(0.01, l.duration / 2) }
        return 0.006
    }
}
