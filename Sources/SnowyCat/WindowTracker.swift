import AppKit
import QuartzCore
import os

private let log = Logger(subsystem: "local.snowycat.app", category: "snow")

// All geometry here is in global "CG" coordinates:
// origin at the top-left of the main display, y grows downwards.

struct CapPoint { var x: CGFloat; var h: CGFloat }

/// A visible stretch of snow on top of one window.
struct CapSegment {
    var edgeY: CGFloat          // the window's top edge
    var points: [CapPoint]      // left → right, h = snow height
}

/// A clump of snow that falls off (shaken window, closed window, "clear all").
struct SnowBurst {
    var rect: CGRect            // region the snow occupied
    var depth: CGFloat          // average snow height
}

/// Snow accumulated on one window.
final class WindowCap {
    static let columnWidth: CGFloat = 4

    let id: CGWindowID
    var owner = ""
    var pid: pid_t = 0
    private(set) var frame: CGRect = .zero
    var fill: [CGFloat] = []        // 0…1 per column: how full that column is
    private(set) var shape: [CGFloat] = []  // 0…1 per column: max-height profile (bumpy, tapered)
    private(set) var growth: [CGFloat] = [] // smooth per-column growth speed
    var history: [(t: TimeInterval, p: CGPoint)] = []
    var shakeCooldownUntil: TimeInterval = 0
    var knockOffRequested = false
    private let seed = CGFloat.random(in: 0..<100)

    init(id: CGWindowID, frame: CGRect, initialFill: CGFloat) {
        self.id = id
        resize(to: frame)
        fill = fill.map { _ in initialFill }
    }

    var averageFill: CGFloat {
        fill.isEmpty ? 0 : fill.reduce(0, +) / CGFloat(fill.count)
    }

    func resize(to newFrame: CGRect) {
        let n = max(3, Int(newFrame.width / Self.columnWidth))
        if n != fill.count {
            let old = fill
            fill = (0..<n).map { i in
                old.isEmpty ? 0 : old[min(old.count - 1, i * old.count / n)]
            }
        }
        let widthChanged = abs(newFrame.width - frame.width) > 0.5 || shape.count != n
        frame = newFrame
        if widthChanged { rebuildShape() }
    }

    private func rebuildShape() {
        let n = fill.count
        let w = frame.width
        let cw = w / CGFloat(n)
        shape = (0..<n).map { i in
            let x = (CGFloat(i) + 0.5) * cw
            let noise = 0.76
                + 0.15 * sin(x / 41 + seed)
                + 0.06 * sin(x / 17 + seed * 2.1)
            // Taper towards the rounded window corners.
            let d = min(x, w - x)
            let t = max(0, min(1, (d - 3) / 20))
            return noise * pow(sin(t * .pi / 2), 0.8)
        }
        growth = (0..<n).map { i in
            let x = (CGFloat(i) + 0.5) * cw
            return 1 + 0.4 * sin(x / 67 + seed * 0.6)
        }
    }

    func height(column i: Int, maxDepth: CGFloat) -> CGFloat {
        fill[i] * shape[i] * maxDepth
    }

    /// Interpolated snow height at global x.
    func height(atX x: CGFloat, maxDepth: CGFloat) -> CGFloat {
        let cw = frame.width / CGFloat(fill.count)
        let u = (x - frame.minX) / cw - 0.5
        let i0 = max(0, min(fill.count - 1, Int(floor(u))))
        let i1 = min(fill.count - 1, i0 + 1)
        let f = max(0, min(1, u - CGFloat(i0)))
        return height(column: i0, maxDepth: maxDepth) * (1 - f) + height(column: i1, maxDepth: maxDepth) * f
    }

    func columnX(_ i: Int) -> CGFloat {
        frame.minX + (CGFloat(i) + 0.5) * frame.width / CGFloat(fill.count)
    }
}

/// Polls the on-screen window list, keeps snow caps per window,
/// works out which parts are visible, and detects shakes.
final class WindowTracker {
    private(set) var segments: [CapSegment] = []
    /// Front-to-back frames of normal app windows (used for full-screen detection).
    private(set) var appWindowFrames: [CGRect] = []

    var onBurst: ((SnowBurst) -> Void)?

    private var caps: [CGWindowID: WindowCap] = [:]
    private var stash: [CGWindowID: (cap: WindowCap, since: TimeInterval)] = [:]
    private var pendingGone: [(cap: WindowCap, since: TimeInterval)] = []
    private var lastSpaceChange: TimeInterval = -100
    private var isFirstUpdate = true

    func noteSpaceChange() { lastSpaceChange = CACurrentMediaTime() }

    /// Recent mouse clicks (global CG coordinates), used to recognise clicks on a window's close button.
    private var recentClicks: [(p: CGPoint, t: TimeInterval)] = []
    func noteClick(at p: CGPoint) {
        let now = CACurrentMediaTime()
        recentClicks.append((p, now))
        recentClicks.removeAll { now - $0.t > 2 }
    }

    /// Snow only falls when we're sure the window was closed: its app quit, or the user
    /// clicked its close button just before it vanished. Anything else (switching windows,
    /// hiding, minimising, Spaces, apps briefly redrawing a window) keeps the snow for later.
    private func closeReason(_ cap: WindowCap, goneAt: TimeInterval) -> String? {
        if let app = NSRunningApplication(processIdentifier: cap.pid), !app.isTerminated {
            // Traffic-light buttons live in the top-left corner (taller for toolbar/tab-strip windows).
            let closeArea = CGRect(x: cap.frame.minX, y: cap.frame.minY, width: 44, height: 60)
            if recentClicks.contains(where: { closeArea.contains($0.p) && $0.t > goneAt - 1.5 && $0.t <= goneAt + 0.1 }) {
                return "close button clicked"
            }
            return nil
        }
        return "app quit"
    }

    func knockOffAll() {
        for cap in caps.values { cap.knockOffRequested = true }
    }

    /// Returns true when any window moved, resized, appeared or disappeared.
    @discardableResult
    func update(now: TimeInterval, dt: TimeInterval, config: SnowConfig, boost: CGFloat) -> Bool {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return false }
        var changed = false
        let ownPID = ProcessInfo.processInfo.processIdentifier

        // 1. Collect windows, front to back.
        var occluders: [CGRect] = []
        var tracked: [(id: CGWindowID, rect: CGRect, occluderIndex: Int, owner: String, pid: pid_t)] = []
        for info in list {
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            let alpha = info[kCGWindowAlpha as String] as? Double ?? 1
            guard alpha > 0.05, layer >= 0, layer < 20 else { continue } // skip Dock, menu bar, overlays
            // Our own pets/fireplace move around a lot; they shouldn't cut the snow on windows.
            if layer != 0, (info[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == ownPID { continue }
            guard
                let boundsObj = info[kCGWindowBounds as String],
                let rect = CGRect(dictionaryRepresentation: boundsObj as! CFDictionary)
            else { continue }
            if layer == 0, rect.width >= 120, rect.height >= 60,
               let num = info[kCGWindowNumber as String] as? Int {
                tracked.append((CGWindowID(num), rect, occluders.count, info[kCGWindowOwnerName as String] as? String ?? "?",
                                pid_t(info[kCGWindowOwnerPID as String] as? Int ?? 0)))
            }
            occluders.append(rect)
        }
        appWindowFrames = tracked.map(\.rect)

        // 2. Update / create caps.
        var seen = Set<CGWindowID>()
        for t in tracked {
            seen.insert(t.id)
            if let cap = caps[t.id] {
                if cap.frame != t.rect { changed = true }
                cap.resize(to: t.rect)
                detectShake(cap, now: now, config: config)
            } else if let restored = stash.removeValue(forKey: t.id)?.cap
                        ?? takePending(t.id) {
                restored.resize(to: t.rect)
                restored.history.removeAll()
                caps[t.id] = restored
            } else if let replaced = takePendingReplacement(for: t.rect) {
                // The app swapped this window for a new one in the same place: keep the snow.
                changed = true
                let cap = WindowCap(id: t.id, frame: t.rect, initialFill: 0)
                cap.fill = replaced.fill.count == cap.fill.count ? replaced.fill : cap.fill.map { _ in replaced.averageFill }
                caps[t.id] = cap
                log.debug("Window of \(t.owner, privacy: .public) was replaced; snow carried over")
            } else {
                changed = true
                let initial: CGFloat = isFirstUpdate ? .random(in: 0.5...0.8) : 0
                caps[t.id] = WindowCap(id: t.id, frame: t.rect, initialFill: initial)
            }
            caps[t.id]?.owner = t.owner
            caps[t.id]?.pid = t.pid
        }
        isFirstUpdate = false

        // 3. Windows that disappeared: closed/minimised → snow falls; Space switch / hide-all → keep it.
        let gone = caps.keys.filter { !seen.contains($0) }
        if !gone.isEmpty { changed = true }
        for id in gone {
            if let cap = caps.removeValue(forKey: id) { pendingGone.append((cap, now)) }
        }
        let massDisappearance = gone.count >= 3
        pendingGone.removeAll { entry in
            guard massDisappearance || now - entry.since > 0.35 else { return false }
            let reason = (massDisappearance || now - lastSpaceChange < 1.0) ? nil : closeReason(entry.cap, goneAt: entry.since)
            if reason == nil {
                log.debug("Window of \(entry.cap.owner, privacy: .public) went away (not closed); snow kept")
                stash[entry.cap.id] = (entry.cap, now)
            } else if config.snowOnWindows, entry.cap.averageFill > 0.05 {
                log.debug("Window of \(entry.cap.owner, privacy: .public) closed (\(reason ?? "", privacy: .public)); snow falls")
                let depth = CGFloat(config.windowSnowDepth) * entry.cap.averageFill
                let f = entry.cap.frame
                onBurst?(SnowBurst(rect: CGRect(x: f.minX, y: f.minY - depth, width: f.width, height: depth), depth: depth))
            }
            return true
        }
        stash = stash.filter { now - $0.value.since < 1800 }

        // 4. Grow snow (only while it is snowing).
        if config.fallingSnow {
            let secondsToFull = 600 - 560 * config.accumulation
            let rate = CGFloat(dt / secondsToFull) * CGFloat(0.5 + config.intensity) * boost
            for cap in caps.values {
                for i in cap.fill.indices where cap.fill[i] < 1 {
                    cap.fill[i] = min(1, cap.fill[i] + rate * cap.growth[i])
                }
            }
        }

        // 5. Visible segments (snow hidden behind windows in front).
        let maxDepth = CGFloat(config.windowSnowDepth)
        var result: [CapSegment] = []
        for t in tracked {
            guard let cap = caps[t.id] else { continue }
            let intervals = visibleIntervals(
                x0: t.rect.minX, x1: t.rect.maxX, y: t.rect.minY,
                occluders: occluders[0..<t.occluderIndex], band: maxDepth
            )

            if cap.knockOffRequested {
                cap.knockOffRequested = false
                if config.snowOnWindows {
                    for iv in intervals {
                        let avg = cap.averageFill * maxDepth
                        if avg > 0.5 {
                            onBurst?(SnowBurst(rect: CGRect(x: iv.0, y: t.rect.minY - avg, width: iv.1 - iv.0, height: avg), depth: avg))
                        }
                    }
                }
                for i in cap.fill.indices { cap.fill[i] = 0 }
                continue
            }

            guard config.snowOnWindows, cap.averageFill > 0.01 else { continue }
            for iv in intervals where iv.1 - iv.0 > 2 {
                var pts = [CapPoint(x: iv.0, h: cap.height(atX: iv.0, maxDepth: maxDepth))]
                for i in cap.fill.indices {
                    let x = cap.columnX(i)
                    if x > iv.0 && x < iv.1 { pts.append(CapPoint(x: x, h: cap.height(column: i, maxDepth: maxDepth))) }
                }
                pts.append(CapPoint(x: iv.1, h: cap.height(atX: iv.1, maxDepth: maxDepth)))

                // Where a window in front cuts the snow, round it off instead of a vertical wall.
                let cutLeft = iv.0 > t.rect.minX + 0.5, cutRight = iv.1 < t.rect.maxX - 0.5
                if cutLeft || cutRight {
                    let soft: CGFloat = 14
                    for k in pts.indices {
                        var f: CGFloat = 1
                        if cutLeft { f = min(f, softEnd((pts[k].x - iv.0) / soft)) }
                        if cutRight { f = min(f, softEnd((iv.1 - pts[k].x) / soft)) }
                        pts[k].h *= f
                    }
                }
                result.append(CapSegment(edgeY: t.rect.minY, points: pts))
            }
        }
        segments = result
        return changed
    }

    private func softEnd(_ t: CGFloat) -> CGFloat {
        let c = max(0, min(1, t))
        return 0.06 + 0.94 * sin(c * .pi / 2)
    }

    private func takePendingReplacement(for rect: CGRect) -> WindowCap? {
        guard let idx = pendingGone.firstIndex(where: {
            abs($0.cap.frame.minX - rect.minX) < 2 && abs($0.cap.frame.minY - rect.minY) < 2
                && abs($0.cap.frame.width - rect.width) < 2
        }) else { return nil }
        return pendingGone.remove(at: idx).cap
    }

    private func takePending(_ id: CGWindowID) -> WindowCap? {
        guard let idx = pendingGone.firstIndex(where: { $0.cap.id == id }) else { return nil }
        return pendingGone.remove(at: idx).cap
    }

    /// Parts of [x0, x1] at height y not covered by any window in front.
    private func visibleIntervals(x0: CGFloat, x1: CGFloat, y: CGFloat,
                                  occluders: ArraySlice<CGRect>, band: CGFloat) -> [(CGFloat, CGFloat)] {
        var ivs: [(CGFloat, CGFloat)] = [(x0, x1)]
        for r in occluders where r.minY <= y + 1 && r.maxY >= y - 3 {
            ivs = ivs.flatMap { iv -> [(CGFloat, CGFloat)] in
                if r.maxX <= iv.0 || r.minX >= iv.1 { return [iv] }
                var out: [(CGFloat, CGFloat)] = []
                if r.minX > iv.0 { out.append((iv.0, r.minX)) }
                if r.maxX < iv.1 { out.append((r.maxX, iv.1)) }
                return out
            }
            if ivs.isEmpty { break }
        }
        return ivs
    }

    /// A shake = at least 3 direction reversals of 30+ pt within ~0.9 s.
    private func detectShake(_ cap: WindowCap, now: TimeInterval, config: SnowConfig) {
        cap.history.append((now, cap.frame.origin))
        cap.history.removeAll { now - $0.t > 0.9 }
        // Only the user shakes windows: ignore movement unless a mouse button is held.
        guard config.shakeToKnockOff, NSEvent.pressedMouseButtons != 0,
              now > cap.shakeCooldownUntil, cap.history.count > 4 else { return }
        let rx = reversals(cap.history.map { $0.p.x })
        let ry = reversals(cap.history.map { $0.p.y })
        if max(rx, ry) >= 3 {
            cap.knockOffRequested = true
            cap.shakeCooldownUntil = now + 1.0
            log.debug("Window of \(cap.owner, privacy: .public) shaken; snow falls")
            cap.history.removeAll()
        }
    }

    private func reversals(_ values: [CGFloat], amplitude: CGFloat = 30) -> Int {
        guard var anchor = values.first else { return 0 }
        var dir = 0, count = 0
        for v in values {
            switch dir {
            case 0:
                if abs(v - anchor) > amplitude { dir = v > anchor ? 1 : -1; anchor = v }
            case 1:
                if v > anchor { anchor = v } else if anchor - v > amplitude { count += 1; dir = -1; anchor = v }
            default:
                if v < anchor { anchor = v } else if v - anchor > amplitude { count += 1; dir = 1; anchor = v }
            }
        }
        return count
    }
}
