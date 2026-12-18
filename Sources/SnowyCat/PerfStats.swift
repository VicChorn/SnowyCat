import Foundation
import QuartzCore

/// Optional timing diagnostics. Enable by launching with SNOWYCAT_PERF=1; prints a summary every 5 s.
enum PerfStats {
    static let enabled = ProcessInfo.processInfo.environment["SNOWYCAT_PERF"] == "1"
    private static var frames = 0, lateFrames = 0
    private static var maxFrameGap = 0.0, maxTick = 0.0, maxRender = 0.0, ticks = 0
    private static var lastFrame = 0.0, since = CACurrentMediaTime()

    static func frame(expectedInterval: Double, renderTime: Double) {
        guard enabled else { return }
        let now = CACurrentMediaTime()
        if lastFrame > 0 {
            let gap = now - lastFrame
            maxFrameGap = max(maxFrameGap, gap)
            if gap > expectedInterval * 1.5 { lateFrames += 1 }
        }
        lastFrame = now
        frames += 1
        maxRender = max(maxRender, renderTime)
        flushIfDue(now)
    }

    static func tick(duration: Double) {
        guard enabled else { return }
        ticks += 1
        maxTick = max(maxTick, duration)
    }

    static func frameLoopStopped() { lastFrame = 0 }

    private static func flushIfDue(_ now: Double) {
        guard now - since >= 5 else { return }
        let line = String(format: "fps=%.1f late=%d maxGap=%.1fms maxRender=%.2fms ticks=%d maxTick=%.2fms\n",
                          Double(frames) / (now - since), lateFrames, maxFrameGap * 1000, maxRender * 1000, ticks, maxTick * 1000)
        FileHandle.standardError.write(line.data(using: .utf8)!)
        frames = 0; lateFrames = 0; maxFrameGap = 0; maxTick = 0; maxRender = 0; ticks = 0; since = now
    }
}
