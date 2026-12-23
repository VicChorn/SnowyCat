import CoreGraphics
import Foundation

/// A tiny pixel canvas: characters stand for palette colours, "." is transparent.
/// Shapes are rasterised onto whole pixels, then an outline pass gives the classic pixel-art look.
struct PixelGrid {
    let w: Int, h: Int
    var px: [Character]

    init(w: Int, h: Int) {
        self.w = w; self.h = h
        px = Array(repeating: ".", count: w * h)
    }

    subscript(x: Int, y: Int) -> Character {
        get { (x >= 0 && y >= 0 && x < w && y < h) ? px[y * w + x] : "." }
        set { if x >= 0 && y >= 0 && x < w && y < h { px[y * w + x] = newValue } }
    }

    // MARK: Shapes (coordinates in pixels, y down; a pixel's centre is x + 0.5)

    mutating func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ ch: Character,
                          clipBottom: Int = Int.max) {
        let y0 = max(0, Int(cy - ry - 1)), y1 = min(h - 1, Int(cy + ry + 1), clipBottom)
        let x0 = max(0, Int(cx - rx - 1)), x1 = min(w - 1, Int(cx + rx + 1))
        guard y0 <= y1, x0 <= x1 else { return }
        for y in y0...y1 { for x in x0...x1 {
            let dx = (Double(x) + 0.5 - cx) / rx, dy = (Double(y) + 0.5 - cy) / ry
            if dx * dx + dy * dy <= 1 { self[x, y] = ch }
        }}
    }

    mutating func triangle(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double), _ ch: Character) {
        func edge(_ p: (Double, Double), _ q: (Double, Double), _ x: Double, _ y: Double) -> Double {
            (q.0 - p.0) * (y - p.1) - (q.1 - p.1) * (x - p.0)
        }
        let minX = max(0, Int(min(a.0, b.0, c.0))), maxX = min(w - 1, Int(max(a.0, b.0, c.0)))
        let minY = max(0, Int(min(a.1, b.1, c.1))), maxY = min(h - 1, Int(max(a.1, b.1, c.1)))
        guard minX <= maxX, minY <= maxY else { return }
        for y in minY...maxY { for x in minX...maxX {
            let px = Double(x) + 0.5, py = Double(y) + 0.5
            let e1 = edge(a, b, px, py), e2 = edge(b, c, px, py), e3 = edge(c, a, px, py)
            if (e1 >= 0 && e2 >= 0 && e3 >= 0) || (e1 <= 0 && e2 <= 0 && e3 <= 0) { self[x, y] = ch }
        }}
    }

    /// A round-ended stroke through the points (e.g. a tail or a leg).
    mutating func stroke(_ pts: [(Double, Double)], radius r: Double, _ ch: Character) {
        guard pts.count > 1 else { return }
        for i in 0..<(pts.count - 1) {
            let (ax, ay) = pts[i], (bx, by) = pts[i + 1]
            let steps = max(1, Int(hypot(bx - ax, by - ay) * 3))
            for s in 0...steps {
                let t = Double(s) / Double(steps)
                ellipse(ax + (bx - ax) * t, ay + (by - ay) * t, r, r, ch)
            }
        }
    }

    mutating func rect(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ ch: Character) {
        for y in y0...y1 { for x in x0...x1 { self[x, y] = ch } }
    }

    /// Draws rows of characters with the top-left at (x, y); "." and " " are skipped.
    mutating func stamp(_ rows: [String], at x: Int, _ y: Int) {
        for (r, row) in rows.enumerated() {
            for (c, ch) in row.enumerated() where ch != "." && ch != " " { self[x + c, y + r] = ch }
        }
    }

    /// Recolours pixels inside `inside` set only (e.g. collar only where there is fur).
    mutating func paint(_ x: Int, _ y: Int, _ ch: Character, onlyOver allowed: Set<Character>) {
        if allowed.contains(self[x, y]) { self[x, y] = ch }
    }

    /// Recolours an elliptical area, but only over the given colours (markings, chest patches).
    mutating func paintEllipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ ch: Character,
                               onlyOver allowed: Set<Character>) {
        let y0 = max(0, Int(cy - ry - 1)), y1 = min(h - 1, Int(cy + ry + 1))
        let x0 = max(0, Int(cx - rx - 1)), x1 = min(w - 1, Int(cx + rx + 1))
        guard y0 <= y1, x0 <= x1 else { return }
        for y in y0...y1 { for x in x0...x1 {
            let dx = (Double(x) + 0.5 - cx) / rx, dy = (Double(y) + 0.5 - cy) / ry
            if dx * dx + dy * dy <= 1, allowed.contains(self[x, y]) { self[x, y] = ch }
        }}
    }

    /// Adds an outline around every pixel whose colour is in `shape`.
    mutating func outline(_ shape: Set<Character>, with ch: Character = "K") {
        let copy = px
        func at(_ x: Int, _ y: Int) -> Character {
            (x >= 0 && y >= 0 && x < w && y < h) ? copy[y * w + x] : "."
        }
        for y in 0..<h { for x in 0..<w where copy[y * w + x] == "." {
            if shape.contains(at(x - 1, y)) || shape.contains(at(x + 1, y))
                || shape.contains(at(x, y - 1)) || shape.contains(at(x, y + 1)) {
                px[y * w + x] = ch
            }
        }}
    }

    /// Tilts a front view's head: rows slide sideways, by three pixels at the
    /// ears (above `top`) down to one just above `neck`.
    func leaning(_ dir: Int, top: Int, neck: Int) -> PixelGrid {
        guard dir != 0 else { return self }
        var out = self
        for y in 0..<min(neck, h) {
            let d = dir * (y < top ? 3 : (y < (top + neck) / 2 ? 2 : 1))
            for x in 0..<w { out[x, y] = self[x - d, y] }
        }
        return out
    }

    /// A front paw pressed flat against the inside of the screen: arm, paw, big pad and three toe beans.
    mutating func screenPaw(at p: (Double, Double), from shoulder: (Double, Double), fur: Character, paw: Character, pad: Character) {
        stroke([shoulder, p], radius: 2.8, "K")
        stroke([shoulder, p], radius: 1.8, fur)
        ellipse(p.0, p.1, 4.4, 4.2, "K")
        ellipse(p.0, p.1, 3.4, 3.2, paw)
        let x = Int(p.0), y = Int(p.1)
        stamp([".b.b.".replacingOccurrences(of: "b", with: String(pad)),
               ".....",
               ".bbb.".replacingOccurrences(of: "b", with: String(pad)),
               ".bbb.".replacingOccurrences(of: "b", with: String(pad))], at: x - 2, y - 2)
        self[x - 3, y] = pad; self[x + 3, y] = pad
    }

    func image(_ palette: [Character: UInt32], alpha: [Character: Double] = [:]) -> CGImage {
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) {
            let ch = px[i]
            guard let v = palette[ch] else { continue }
            let a = alpha[ch] ?? 1
            bytes[i * 4] = UInt8(Double((v >> 16) & 255) * a)
            bytes[i * 4 + 1] = UInt8(Double((v >> 8) & 255) * a)
            bytes[i * 4 + 2] = UInt8(Double(v & 255) * a)
            bytes[i * 4 + 3] = UInt8(255 * a)
        }
        let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }
}
