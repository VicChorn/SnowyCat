// README animation for the Christmas lights: three looks, on the window in use only.
import AppKit

private func picture(_ a: LightsArt, _ s: LightStrip, t: Double, snow: (Double) -> Double) -> CGImage? {
    var px = [UInt32](repeating: 0, count: s.w * s.h)
    px.withUnsafeMutableBufferPointer {
        a.draw(s, levels: s.bulbs.map { LightsArt.level(.twinkle, bulb: $0.i, t) },
               snow: s.bulbs.map { snow(s.together ?? $0.x + Double(s.ox)) }, into: $0.baseAddress!, stride: s.w)
    }
    let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    return px.withUnsafeMutableBytes {
        CGContext(data: $0.baseAddress, width: s.w, height: s.h, bitsPerComponent: 8, bytesPerRow: s.w * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)?.makeImage()
    }
}

func renderLights() {
    let W = 760, H = 300, depth = 22.0, z = 2.0
    let wins = [CGRect(x: 40, y: 96, width: 400, height: 170), CGRect(x: 330, y: 140, width: 390, height: 130)]
    func hill(_ x: Double, _ w: Double, _ seed: Double) -> Double {
        depth * (0.76 + 0.15 * sin(x / 41 + seed) + 0.06 * sin(x / 17 + seed * 2.1)) * pow(sin(max(0, min(1, (min(x, w - x) - 3) / 20)) * .pi / 2), 0.8)
    }
    func scene(_ place: LightPlace) -> (Scene, Double) -> Void {
        let gap = place == .dots ? 46.0 : 62
        let art = LightsArt(LightSpec(style: .globes, place: place, x: gap, y: depth, count: 1, size: z, glow: true, outline: false), unit: 1)
        return { sc, t in
            // The left window is in use first, then the right one: the lights fade over.
            let u = max(0, min(1, (t - 1.5) / 0.6)), first = t < 1.5
            for k in first ? [1, 0] : [0, 1] {
                let r = wins[k], w = Double(r.width), seed = Double(k) * 3 + 1, c = sc.c
                c.ctx.setFillColor(rgb(k == 0 ? 0xf4f5f7 : 0x20242c))
                c.ctx.addPath(CGPath(roundedRect: r, cornerWidth: 9, cornerHeight: 9, transform: nil)); c.ctx.fillPath()
                c.ctx.saveGState()
                c.ctx.addPath(CGPath(roundedRect: r, cornerWidth: 9, cornerHeight: 9, transform: nil)); c.ctx.clip()
                c.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: 28), rgb(k == 0 ? 0xd9dde4 : 0x3a404c))
                c.ctx.restoreGState()
                let inUse = (k == 0) == first
                for (i, col) in ([0xff5f57, 0xfebc2e, 0x28c840] as [UInt32]).enumerated() {
                    c.ctx.setFillColor(rgb(inUse ? col : 0x9aa1ac)); c.ctx.fillEllipse(in: CGRect(x: r.minX + 12 + CGFloat(i) * 18, y: r.minY + 9, width: 11, height: 11))
                }
                for (i, f) in [0.7, 0.5, 0.62].enumerated() {
                    c.fill(CGRect(x: r.minX + 18, y: r.minY + 46 + CGFloat(i) * 20, width: r.width * f, height: 8), rgb(k == 0 ? 0xdfe3ea : 0x3a404c))
                }
                let top = CGMutablePath()
                top.move(to: CGPoint(x: r.minX + 3, y: r.minY + 1))
                for x in stride(from: 2.0, through: w - 2, by: 3) { top.addLine(to: CGPoint(x: Double(r.minX) + x, y: Double(r.minY) - hill(x, w, seed))) }
                top.addLine(to: CGPoint(x: r.maxX - 3, y: r.minY + 1))
                c.ctx.addPath(top); c.ctx.setFillColor(rgb(0xf9fbff)); c.ctx.fillPath()
                let alpha = k == 0 ? 1 - u : u
                guard alpha > 0 else { continue }
                for s in art.strips(width: w, height: Double(r.height)) {
                    guard let img = picture(art, s, t: t, snow: { hill($0, w, seed) }) else { continue }
                    c.image(img, x: r.minX + CGFloat(s.ox), y: r.minY + CGFloat(s.oy), w: CGFloat(s.w), h: CGFloat(s.h), alpha: alpha)
                }
            }
        }
    }
    render("lights.gif", w: W, h: H, ground: 282, fps: 10, snow: 60, segments: [
        ("Tucked in the snow", 3.4, scene(.tuck)), ("Pinpricks", 3.4, scene(.dots)), ("A sprig in the corner", 3.4, scene(.corner)),
    ])
}
