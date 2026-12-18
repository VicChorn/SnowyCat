// Draws the SnowyCat app icon (1024×1024 PNG). Usage: swift scripts/make_icon.swift out.png
import AppKit
let S: CGFloat = 1024
let img = NSImage(size: NSSize(width: S, height: S), flipped: false) { _ in
    let ctx = NSGraphicsContext.current!.cgContext
    // macOS icon grid: 824pt rounded square centred in 1024 canvas
    let r = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: r, cornerWidth: 185, cornerHeight: 185, transform: nil)
    // drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor(white: 0, alpha: 0.35).cgColor)
    ctx.addPath(shape); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()
    // night-sky gradient
    ctx.saveGState(); ctx.addPath(shape); ctx.clip()
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        NSColor(calibratedRed: 0.20, green: 0.33, blue: 0.62, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.07, green: 0.09, blue: 0.22, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    // little background flakes
    var rng = SystemRandomNumberGenerator()
    for _ in 0..<38 {
        let d = CGFloat.random(in: 6...16, using: &rng)
        let p = CGPoint(x: .random(in: 120...904, using: &rng), y: .random(in: 260...900, using: &rng))
        ctx.setFillColor(NSColor(white: 1, alpha: .random(in: 0.25...0.7, using: &rng)).cgColor)
        ctx.fillEllipse(in: CGRect(x: p.x - d/2, y: p.y - d/2, width: d, height: d))
    }
    // snowdrift at the bottom
    let drift = CGMutablePath()
    drift.move(to: CGPoint(x: 90, y: 90)); drift.addLine(to: CGPoint(x: 90, y: 250))
    drift.addCurve(to: CGPoint(x: 520, y: 230), control1: CGPoint(x: 250, y: 330), control2: CGPoint(x: 380, y: 300))
    drift.addCurve(to: CGPoint(x: 934, y: 280), control1: CGPoint(x: 680, y: 160), control2: CGPoint(x: 820, y: 330))
    drift.addLine(to: CGPoint(x: 934, y: 90)); drift.closeSubpath()
    ctx.setFillColor(NSColor(calibratedRed: 0.42, green: 0.5, blue: 0.66, alpha: 0.6).cgColor)
    ctx.saveGState(); ctx.translateBy(x: 0, y: -10); ctx.addPath(drift); ctx.fillPath(); ctx.restoreGState()
    ctx.setFillColor(NSColor(calibratedRed: 0.975, green: 0.985, blue: 1, alpha: 1).cgColor)
    ctx.addPath(drift); ctx.fillPath()
    // snow cap on the top edge
    let cap = CGMutablePath()
    cap.move(to: CGPoint(x: 90, y: 940)); cap.addLine(to: CGPoint(x: 90, y: 860))
    cap.addCurve(to: CGPoint(x: 400, y: 850), control1: CGPoint(x: 180, y: 820), control2: CGPoint(x: 300, y: 830))
    cap.addCurve(to: CGPoint(x: 700, y: 845), control1: CGPoint(x: 520, y: 815), control2: CGPoint(x: 600, y: 830))
    cap.addCurve(to: CGPoint(x: 934, y: 860), control1: CGPoint(x: 800, y: 820), control2: CGPoint(x: 880, y: 830))
    cap.addLine(to: CGPoint(x: 934, y: 940)); cap.closeSubpath()
    ctx.setFillColor(NSColor(calibratedRed: 0.42, green: 0.5, blue: 0.66, alpha: 0.6).cgColor)
    ctx.saveGState(); ctx.translateBy(x: 0, y: -8); ctx.addPath(cap); ctx.fillPath(); ctx.restoreGState()
    ctx.setFillColor(NSColor(calibratedRed: 0.975, green: 0.985, blue: 1, alpha: 1).cgColor)
    ctx.addPath(cap); ctx.fillPath()
    ctx.restoreGState()
    // big snowflake
    let cfg = NSImage.SymbolConfiguration(pointSize: 400, weight: .semibold)
    if let flake = NSImage(systemSymbolName: "snowflake", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let tinted = NSImage(size: flake.size, flipped: false) { rect in
            flake.draw(in: rect); NSColor.white.set(); rect.fill(using: .sourceAtop); return true }
        let s = tinted.size, scale = 470 / max(s.width, s.height)
        let w = s.width * scale, h = s.height * scale
        ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 24, color: NSColor(calibratedRed: 0.5, green: 0.7, blue: 1, alpha: 0.8).cgColor)
        tinted.draw(in: CGRect(x: 512 - w/2, y: 560 - h/2, width: w, height: h))
    }
    return true
}
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"))
