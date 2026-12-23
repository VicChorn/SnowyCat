import AppKit
import QuartzCore
import os

/// `--shake-demo=<pid>`: that app's windows can be shaken by moving them without the mouse (testing).
private let shakeDemo = CommandLine.arguments.compactMap { $0.hasPrefix("--shake-demo=") ? pid_t($0.dropFirst(13)) : nil }.first
private let log = Logger(subsystem: "local.snowycat.app", category: "snow")

// All geometry here is in global "CG" coordinates:
// origin at the top-left of the main display, y grows downwards.

struct CapPoint { var x: CGFloat; var h: CGFloat }

/// A visible stretch of snow on top of one window.
struct CapSegment {
    let id: CGWindowID
    var origin: CGPoint         // the window's top-left corner
    var edgeY: CGFloat          // the window's top edge
    var points: [CapPoint]      // left → right, h = snow height
}

/// A visible stretch of a window's top edge that a pet could stand on (global CG coordinates).
struct Ledge {
    let id: CGWindowID
    let frame: CGRect           // the whole window
    let x0: CGFloat, x1: CGFloat
    let snow: CGFloat           // average snow depth on it
}

/// A normal app window, front to back.
struct TrackedWindow {
    let id: CGWindowID
    let pid: pid_t
    let frame: CGRect
    var occluderIndex = 0       // how many entries of `occluders` are in front of it
}

/// How snow comes off a window.
enum ShakeStyle: String, Codable, CaseIterable, Identifiable {
    case chunks, curtain, clumps
    var id: String { rawValue }
    var title: String {
        switch self {
        case .chunks: return "Breaking chunks"
        case .curtain: return "Crumbling curtain"
        case .clumps: return "Soft clumps"
        }
    }

    /// Which columns come loose together, and after how many seconds. `dir`: which way the window was going.
    func pieces(columns n: Int, dir: CGFloat) -> [(delay: TimeInterval, from: Int, to: Int)] {
        var out: [(delay: TimeInterval, from: Int, to: Int)] = [], i = 0
        let whole = min(1.1, 0.3 + Double(n) * 4 / 1200)
        while i < n {
            let w = self == .chunks ? Int.random(in: 5...13) : self == .curtain ? 3 : n
            let j = min(n, i + w), q = Double(i) / Double(n)
            let delay = self == .chunks ? .random(in: 0...0.4) : self == .curtain ? (dir >= 0 ? q : 1 - q) * whole + .random(in: 0...0.06) : 0
            out.append((delay, i, j))
            i = j
        }
        return out
    }
}

/// A clump of snow that falls off (shaken window, closed window, "clear all").
struct SnowBurst {
    var rect: CGRect            // region the snow occupied
    var depth: CGFloat          // average snow height
    var style = ShakeStyle.clumps
    var dir: CGFloat = 0        // which way it's thrown: -1…1
    var delay: TimeInterval = 0
}

/// How snow gathers. Each spot starts catching snow at its own moment, so it begins as scattered
/// specks, grows into patches, joins into a thin layer and then into mounds. Full height is unchanged.
enum SnowGrowth {
    /// 0…0.45: how much snow must have fallen before this spot (x in points) shows any.
    static func delay(_ x: CGFloat, seed: CGFloat) -> CGFloat {
        let n = 0.45 * sin(x / 7.3 + seed * 3.1) + 0.33 * sin(x / 19 + seed * 1.3) + 0.22 * sin(x / 47 + seed * 0.7)
        return 0.225 * (1 + n)
    }
    static func settled(_ fill: CGFloat, delay: CGFloat) -> CGFloat { max(0, (fill - delay) / (1 - delay)) }
    /// Thinner than this (in points) isn't drawn.
    static let visible: CGFloat = 0.3

    /// The stretches of `pts` that have visible snow on them.
    static func patches(_ pts: [CapPoint]) -> [[CapPoint]] {
        var out: [[CapPoint]] = [], run: [CapPoint] = []
        for (i, p) in pts.enumerated() {
            if p.h > visible {
                if run.isEmpty, i > 0 { run.append(CapPoint(x: pts[i - 1].x, h: 0)) }
                run.append(p)
            } else if !run.isEmpty {
                run.append(CapPoint(x: p.x, h: 0))
                out.append(run)
                run = []
            }
        }
        if run.count > 1 { out.append(run) }
        return out
    }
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
    private var delay: [CGFloat] = []       // when each column starts to show snow
    private(set) var growth: [CGFloat] = [] // smooth per-column growth speed
    var history: [(t: TimeInterval, p: CGPoint)] = []
    var shakeCooldownUntil: TimeInterval = 0
    var knockOffRequested = false
    var loose: [(at: TimeInterval, from: Int, to: Int)] = []    // snow about to come off
    var dir: CGFloat = 1                                        // last sideways movement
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
        delay = (0..<n).map { i in SnowGrowth.delay((CGFloat(i) + 0.5) * cw, seed: seed) }
        growth = (0..<n).map { i in
            let x = (CGFloat(i) + 0.5) * cw
            return 1 + 0.4 * sin(x / 67 + seed * 0.6)
        }
    }

    /// The snow you can see on these columns, on average.
    func meanHeight(_ columns: Range<Int>, maxDepth: CGFloat) -> CGFloat {
        columns.reduce(0) { let h = height(column: $1, maxDepth: maxDepth); return h < SnowGrowth.visible ? $0 : $0 + h } / CGFloat(max(1, columns.count))
    }

    func height(column i: Int, maxDepth: CGFloat) -> CGFloat {
        SnowGrowth.settled(fill[i], delay: delay[i]) * shape[i] * maxDepth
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
    /// Window level of the snow caps. Windows above it are drawn over the snow by macOS, so only
    /// the ones below it are worked out here.
    static let capsLevel = 19

    private(set) var segments: [CapSegment] = []
    /// Visible window tops, for pets that climb (demo).
    private(set) var ledges: [Ledge] = []
    /// Normal app windows, front to back, for pets that nudge windows.
    private(set) var windows: [TrackedWindow] = []
    /// Everything that can cover a window, front to back.
    private(set) var occluders: [CGRect] = []

    /// The front-most window that moved (without changing size) in the last update.
    private(set) var movedWindow: TrackedWindow?

    var onBurst: ((SnowBurst) -> Void)?

    private var caps: [CGWindowID: WindowCap] = [:]
    private var stash: [CGWindowID: (cap: WindowCap, since: TimeInterval)] = [:]
    private var pendingGone: [(cap: WindowCap, since: TimeInterval)] = []
    private var lastSpaceChange: TimeInterval = -100
    private var lastLayout: [CGRect] = []       // what the current segments were worked out for
    private var lastBuild: TimeInterval = -100
    private var lastConfig: SnowConfig?
    private var pendingGrowth: CGFloat = 0      // snow that fell since the last build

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

    /// Is something (a video, a game, a presentation) full screen here? A full-screen app often has small
    /// windows of its own in front, such as a hidden toolbar, so it needn't be the very first one.
    static func isFullScreen(_ screen: CGRect, _ windows: [TrackedWindow]) -> Bool {
        guard let i = windows.firstIndex(where: {
            abs($0.frame.minX - screen.minX) < 2 && abs($0.frame.minY - screen.minY) < 2
                && abs($0.frame.width - screen.width) < 2 && abs($0.frame.height - screen.height) < 2
        }) else { return false }
        return windows[..<i].allSatisfy {
            let part = $0.frame.intersection(screen)
            return $0.pid == windows[i].pid || part.isNull || part.width * part.height < screen.width * screen.height * 0.15
        }
    }

    func knockOffAll() {
        for cap in caps.values { cap.knockOffRequested = true }
    }

    /// Returns true when any window moved, resized, appeared or disappeared.
    @discardableResult
    func update(now: TimeInterval, dt: TimeInterval, config: SnowConfig, boost: CGFloat) -> Bool {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [NSDictionary] else { return false }   // NSDictionary: only the values we read get converted
        var changed = false
        let ownPID = ProcessInfo.processInfo.processIdentifier

        // 1. Collect windows, front to back.
        var occluders: [CGRect] = []
        var tracked: [(id: CGWindowID, rect: CGRect, occluderIndex: Int, owner: String, pid: pid_t)] = []
        for info in list {
            let layer = info[kCGWindowLayer] as? Int ?? 0
            guard layer >= 0, layer <= Self.capsLevel else { continue }   // skip Dock, menu bar, pop-ups, overlays
            let alpha = info[kCGWindowAlpha] as? Double ?? 1
            guard alpha > 0.05 else { continue }
            // Our own pets/fireplace move around a lot; they shouldn't cut the snow on windows.
            if layer != 0, (info[kCGWindowOwnerPID] as? Int).map(pid_t.init) == ownPID
                || info[kCGWindowOwnerName] as? String == "SnowyCat" { continue }
            guard
                let boundsObj = info[kCGWindowBounds],
                let rect = CGRect(dictionaryRepresentation: boundsObj as! CFDictionary)
            else { continue }
            if layer == 0, rect.width >= 120, rect.height >= 60,
               let num = info[kCGWindowNumber] as? Int {
                tracked.append((CGWindowID(num), rect, occluders.count, info[kCGWindowOwnerName] as? String ?? "?",
                                pid_t(info[kCGWindowOwnerPID] as? Int ?? 0)))
            }
            occluders.append(rect)
        }
        windows = tracked.map { TrackedWindow(id: $0.id, pid: $0.pid, frame: $0.rect, occluderIndex: $0.occluderIndex) }
        self.occluders = occluders

        // 2. Update / create caps.
        movedWindow = nil
        var seen = Set<CGWindowID>()
        for t in tracked {
            seen.insert(t.id)
            if let cap = caps[t.id] {
                if cap.frame != t.rect {
                    changed = true
                    if movedWindow == nil, cap.frame.size == t.rect.size {
                        movedWindow = TrackedWindow(id: t.id, pid: t.pid, frame: t.rect)
                    }
                }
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
                caps[t.id] = WindowCap(id: t.id, frame: t.rect, initialFill: 0)
            }
            caps[t.id]?.owner = t.owner
            caps[t.id]?.pid = t.pid
        }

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
                let f = entry.cap.frame
                let column = f.width / CGFloat(entry.cap.fill.count)
                for p in config.shakeStyle.pieces(columns: entry.cap.fill.count, dir: 1) {
                    let depth = entry.cap.meanHeight(p.from..<p.to, maxDepth: CGFloat(config.windowSnowDepth))
                    guard depth > 0 else { continue }
                    onBurst?(SnowBurst(rect: CGRect(x: f.minX + CGFloat(p.from) * column, y: f.minY - depth, width: CGFloat(p.to - p.from) * column, height: depth),
                                       depth: depth, style: config.shakeStyle, delay: p.delay))
                }
            }
            return true
        }
        stash = stash.filter { now - $0.value.since < 1800 }

        // 4. Grow snow (only while it is snowing).
        if config.fallingSnow {
            let secondsToFull = 600 - 560 * config.accumulation
            pendingGrowth += CGFloat(dt / secondsToFull) * CGFloat(0.5 + config.intensity) * boost
        }

        // Nothing moved: snow grows so slowly that working it out once a second is plenty.
        let shaken = caps.values.contains { $0.knockOffRequested || !$0.loose.isEmpty }
        if !changed, !shaken, occluders == lastLayout, config == lastConfig,
           now - lastBuild < (boost > 1 ? 0.1 : 1) { return false }
        lastLayout = occluders
        lastConfig = config
        lastBuild = now
        if pendingGrowth > 0 {
            for cap in caps.values {
                for i in cap.fill.indices where cap.fill[i] < 1 {
                    cap.fill[i] = min(1, cap.fill[i] + pendingGrowth * cap.growth[i])
                }
            }
            pendingGrowth = 0
        }

        // 5. Visible segments (snow hidden behind windows in front).
        let maxDepth = CGFloat(config.windowSnowDepth)
        var result: [CapSegment] = []
        var tops: [Ledge] = []
        for t in tracked {
            guard let cap = caps[t.id] else { continue }
            let intervals = visibleIntervals(
                x0: t.rect.minX, x1: t.rect.maxX, y: t.rect.minY,
                occluders: occluders[0..<t.occluderIndex], band: maxDepth
            )
            let snowDepth = config.snowOnWindows ? cap.averageFill * maxDepth : 0
            for iv in intervals where iv.1 - iv.0 > 40 {
                tops.append(Ledge(id: t.id, frame: t.rect, x0: iv.0, x1: iv.1, snow: snowDepth))
            }

            if cap.knockOffRequested, config.shakeStyle != .clumps {
                cap.knockOffRequested = false
                if cap.loose.isEmpty {
                    cap.loose = config.shakeStyle.pieces(columns: cap.fill.count, dir: cap.dir).map { (now + $0.delay, $0.from, $0.to) }
                }
            }
            if !cap.loose.isEmpty { dropLoose(cap, now: now, config: config, intervals: intervals) }

            if cap.knockOffRequested {
                cap.knockOffRequested = false
                if config.snowOnWindows {
                    for iv in intervals {
                        let avg = cap.meanHeight(cap.fill.indices, maxDepth: maxDepth)
                        if avg > 0 {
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
                for p in SnowGrowth.patches(pts) { result.append(CapSegment(id: t.id, origin: t.rect.origin, edgeY: t.rect.minY, points: p)) }
            }
        }
        segments = result
        ledges = tops
        return changed || shaken
    }

    /// How deep the snow is on a window, `x` points from its left edge.
    func snowDepth(on id: CGWindowID, at x: CGFloat, _ config: SnowConfig) -> CGFloat {
        guard config.snowOnWindows, let cap = caps[id] else { return 0 }
        let h = cap.height(atX: cap.frame.minX + x, maxDepth: CGFloat(config.windowSnowDepth))
        return h < SnowGrowth.visible ? 0 : h
    }

    /// Lets go of the pieces whose moment has come.
    private func dropLoose(_ cap: WindowCap, now: TimeInterval, config: SnowConfig, intervals: [(CGFloat, CGFloat)]) {
        let depth = CGFloat(config.windowSnowDepth), column = cap.frame.width / CGFloat(cap.fill.count)
        cap.loose.removeAll { p in
            guard now >= p.at else { return false }
            let to = min(p.to, cap.fill.count)
            guard p.from < to else { return true }
            // Only the columns that have snow, and how much there really is on them.
            let heights = (p.from..<to).map { cap.height(column: $0, maxDepth: depth) }
            let first = heights.firstIndex { $0 >= SnowGrowth.visible } ?? 0, last = heights.lastIndex { $0 >= SnowGrowth.visible } ?? -1
            let h = last < first ? 0 : heights[first...last].reduce(0, +) / CGFloat(last - first + 1)
            let x0 = cap.frame.minX + CGFloat(p.from + first) * column, x1 = cap.frame.minX + CGFloat(p.from + last + 1) * column
            if config.snowOnWindows, h > 0, intervals.contains(where: { $0.0 <= (x0 + x1) / 2 && $0.1 >= (x0 + x1) / 2 }) {
                onBurst?(SnowBurst(rect: CGRect(x: x0, y: cap.frame.minY - h, width: x1 - x0, height: h), depth: h,
                                   style: config.shakeStyle, dir: cap.dir))
            }
            for i in p.from..<to { cap.fill[i] = 0 }
            return true
        }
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
        if let l = cap.history.last, l.p.x != cap.frame.minX { cap.dir = cap.frame.minX > l.p.x ? 1 : -1 }
        cap.history.append((now, cap.frame.origin))
        cap.history.removeAll { now - $0.t > 0.9 }
        // Only the user shakes windows: ignore movement unless a mouse button is held.
        guard config.shakeToKnockOff, NSEvent.pressedMouseButtons != 0 || cap.pid == shakeDemo,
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
