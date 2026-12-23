import AppKit
import Metal
import QuartzCore

// A tiny Metal renderer for falling snow and falling clumps.
//
// Why: every flake's position is a pure function of time, computed on the GPU.
// The CPU does no per-flake work at all — it only sends a few numbers per frame —
// and the render loop stops completely when there is nothing to animate.

private let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Flake { float2 base; float speed; float size; float alpha; float depth; float swayAmp; float swayFreq; float swayPhase; float dice; };
struct Clump { float2 p0; float2 v0; float t0; float life; float size; float gravity; float kind; float height; float spin; float seed; };
struct COut { float4 position [[position]]; float pointSize [[point_size]]; float alpha; float kind [[flat]]; float2 half_ [[flat]]; float2 turn [[flat]]; float points [[flat]]; float seed [[flat]]; };
struct Uniforms { float2 viewSize; float fallTime; float windOffset; float sizeScale; float alphaScale; float pointScale; float now; float margin; float activeCount; float look; float strength; float4 fill; float4 deep; };
struct VOut { float4 position [[position]]; float pointSize [[point_size]]; float alpha; float room [[flat]]; float cells [[flat]]; float cell [[flat]]; };

static float4 toClip(float2 p, float2 size) { return float4(p / size * 2.0 - 1.0, 0, 1); }

vertex VOut flakeVertex(uint vid [[vertex_id]], constant Flake *flakes [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    Flake f = flakes[vid];
    float m = u.margin;
    float H = u.viewSize.y + 2 * m, W = u.viewSize.x + 2 * m;
    float y = u.viewSize.y + m - fmod(f.base.y * H + u.fallTime * f.speed, H);
    float x = f.base.x * W + u.windOffset * f.depth + f.swayAmp * sin(u.fallTime * f.swayFreq + f.swayPhase);
    x = fmod(fmod(x, W) + W, W) - m;
    // Flakes beyond the active count fade out smoothly (intensity changes, snow stopping).
    float fade = saturate((u.activeCount - float(vid)) / (0.15 * u.activeCount + 1.0));
    VOut o;
    o.alpha = u.alphaScale * fade;
    if (u.look <= 1) {
        // Flat pixels: a speck (1 cell), or a little crystal 3, 5 or 7 cells across. They glide between pixels: snapped to whole ones they would visibly jump.
        bool near = f.depth > 0.8;
        float z = u.sizeScale / 0.65, cell = max(1.0, round(u.pointScale));
        o.cells = 1;
        float n = max(1.0, round(z * (near ? 2.0 : u.look == 1 && f.dice > 0.5 ? 2.0 : 1.0)));
        if (u.look == 1 && near && f.dice < 0.55) { float s = (4.4 + f.dice * 3.0) * z; n = o.cells = s < 4 ? 3 : s < 6 ? 5 : 7; }
        o.cell = o.cells > 1 ? cell : n * cell;
        o.position = toClip(float2(x, y), u.viewSize);
        o.pointSize = o.cells * o.cell + 2.0;       // room for the soft edge between pixels
        o.alpha *= near ? 0.95 : 0.75;
        return o;
    }
    o.cells = 0;
    o.room = u.look == 4 ? 1.55 : u.look == 3 ? 1.2 : 1.0;      // for what is drawn outside the flake itself
    o.position = toClip(float2(x, y), u.viewSize);
    o.pointSize = f.size * u.sizeScale * u.pointScale * o.room;
    o.alpha *= f.alpha;
    return o;
}

vertex COut clumpVertex(uint vid [[vertex_id]], constant Clump *clumps [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    Clump c = clumps[vid];
    float age = u.now - c.t0;
    COut o;
    o.kind = c.kind; o.seed = c.seed; o.half_ = float2(c.size, c.height) * 0.5;
    if (age < 0 || age > c.life) { o.position = float4(-2, -2, 0, 1); o.pointSize = 0; o.alpha = 0; return o; }
    float2 p = c.p0 + c.v0 * age + float2(0, -0.5 * c.gravity * age * age);
    o.position = toClip(p, u.viewSize);
    // A slab turns as it falls; its square has room for it at any angle.
    o.points = c.kind == 1 ? length(float2(c.size, c.height)) + 10 : c.size;
    o.pointSize = o.points * u.pointScale;
    o.turn = float2(cos(c.spin * age), sin(c.spin * age));
    o.alpha = c.kind == 1 || c.kind == 2 ? 1.0 : 1.0 - smoothstep(c.life * 0.6, c.life, age);
    return o;
}

// kind: 0 soft clump, 1 slab, 2 crumb, 3 powder
fragment float4 clumpFragment(COut in [[stage_in]], constant Uniforms &u [[buffer(1)]], float2 pc [[point_coord]]) {
    if (in.kind != 1) {
        float r = length(pc - 0.5) * 2.0;
        float a = (1.0 - smoothstep(in.kind == 2 ? 0.7 : 0.35, 1.0, r)) * in.alpha;
        return float4(mix(u.fill.rgb, u.deep.rgb, 0.18) * a, a);     // a touch deeper, to show on white
    }
    float2 p = float2(pc.x - 0.5, 0.5 - pc.y) * in.points;
    p = float2(p.x * in.turn.x + p.y * in.turn.y, p.y * in.turn.x - p.x * in.turn.y);
    float q = clamp(p.x / in.half_.x, -1.0, 1.0);
    float h = in.half_.y * pow(1.0 - q * q, 0.25) * (0.85 + 0.15 * sin(p.x / 5.0 + in.seed));
    float d = min(h - abs(p.y), in.half_.x - abs(p.x));
    float a = smoothstep(-0.5, 0.5, d);
    float3 c = mix(u.fill.rgb * float3(0.84, 0.88, 0.94), u.fill.rgb, smoothstep(0.5, 4.0, p.y + h));   // shaded underneath
    float b = 0.26 * smoothstep(-4.5, 0.5, d) * (1.0 - a);       // a soft halo, to show on white
    return float4(c * a + u.deep.rgb * 0.6 * b, a + b);
}

static float ball(float2 p) { return 1.0 - smoothstep(0.35, 1.0, length(p)); }

constant uint crystals[3][7] = { {2, 7, 2, 0, 0, 0, 0}, {4, 21, 14, 21, 4, 0, 0}, {8, 42, 28, 127, 28, 42, 8} };

static float filled(float x, float y, float n) {
    if (x < 0 || y < 0 || x >= n || y >= n) return 0;
    return n == 1 ? 1.0 : float((crystals[uint(n) / 2 - 1][uint(y)] >> uint(x)) & 1);
}

// look: 0 powder, 1 specks and crystals, 2 round, 3 round with an outline, 4 round with a shadow
fragment float4 softDot(VOut in [[stage_in]], constant Uniforms &u [[buffer(1)]], float2 pc [[point_coord]]) {
    if (in.cells > 0) {
        // How much of this pixel the flake covers: a pixel can lie across two cells each way.
        float side = in.cells * in.cell;
        float2 lo = (pc - 0.5) * (side + 2.0) + side * 0.5 - 0.5, hi = lo + 1.0;
        float2 a = floor(lo / in.cell), b = floor(hi / in.cell);
        float2 wb = select(hi - b * in.cell, float2(0.0), a == b), wa = 1.0 - wb;
        float cover = filled(a.x, a.y, in.cells) * wa.x * wa.y + filled(b.x, a.y, in.cells) * wb.x * wa.y
                    + filled(a.x, b.y, in.cells) * wa.x * wb.y + filled(b.x, b.y, in.cells) * wb.x * wb.y;
        return float4(mix(float3(1.0), u.deep.rgb, 0.475 * u.strength), 1.0) * in.alpha * cover;
    }
    float2 p = (pc - 0.5) * 2.0 * in.room;
    float3 under = u.deep.rgb;
    float a = ball(p), b = 0.0;
    if (u.look == 4) { b = ball(p - float2(0.15, 0.5)) * min(0.7, 0.3 * u.strength); under *= float3(0.55, 0.55, 0.62); }
    else if (u.look == 3) { b = ball(p / 1.2) * min(0.8, 0.24 * u.strength); a = ball(p / 0.9); }
    b *= 1.0 - a;
    return float4(float3(a) + under * b, a + b) * in.alpha;     // premultiplied
}
"""

private struct Flake {
    var base: SIMD2<Float>
    var speed: Float, size: Float, alpha: Float, depth: Float
    var swayAmp: Float, swayFreq: Float, swayPhase: Float, dice: Float = .random(in: 0...1)
}

private struct Clump {
    var p0: SIMD2<Float>, v0: SIMD2<Float>
    var t0: Float, life: Float, size: Float, gravity: Float
    var kind: Float, height: Float, spin: Float, seed: Float
}

/// Something that falls off a window. View coordinates (origin bottom-left), points and seconds.
struct FallingPiece {
    enum Kind: Float { case soft = 0, chunk, crumb, dust }
    var p: CGPoint, v: CGVector
    var delay: CGFloat, life: CGFloat, size: CGFloat, gravity: CGFloat
    var kind = Kind.soft
    var height: CGFloat = 0, spin: CGFloat = 0, seed: CGFloat = 0
}

private struct Uniforms {
    var viewSize: SIMD2<Float>
    var fallTime: Float, windOffset: Float, sizeScale: Float, alphaScale: Float
    var pointScale: Float, now: Float, margin: Float, activeCount: Float
    var look: Float, strength: Float
    var fill: SIMD4<Float>, deep: SIMD4<Float>
}

private enum GPU {
    static let device = MTLCreateSystemDefaultDevice()
    static let queue = device?.makeCommandQueue()
    static let pipelines: (flake: MTLRenderPipelineState, clump: MTLRenderPipelineState)? = {
        guard let device, let lib = try? device.makeLibrary(source: shaderSource, options: nil) else { return nil }
        func make(_ vertex: String, _ fragment: String) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: vertex)
            d.fragmentFunction = lib.makeFunction(name: fragment)
            let a = d.colorAttachments[0]!
            a.pixelFormat = .bgra8Unorm
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .one
            a.sourceAlphaBlendFactor = .one
            a.destinationRGBBlendFactor = .oneMinusSourceAlpha
            a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let f = make("flakeVertex", "softDot"), let c = make("clumpVertex", "clumpFragment") else { return nil }
        return (f, c)
    }()
}

final class SnowRenderer: NSView {
    // Targets set from settings
    var targetActive: Float = 0
    var sizeScale: Float = 1
    var speedScale: Float = 1
    var windSpeed: Float = 0          // points per second (near flakes)
    var look = FlakeLook.powder
    var strength: Float = 1
    var tint = SnowTint.white
    var framesPerSecond = 30 { didSet { updateLoopRate() } }
    var isVisible = true { didSet { wake() } }
    /// 1 = full resolution; 0.5 = half (Battery saver, only on Retina displays: elsewhere single pixels would show). Flakes are soft dots, so it looks nearly the same
    /// while the GPU and the window compositor touch 4× fewer pixels.
    var resolutionScale: CGFloat = 1 { didSet { if resolutionScale != oldValue { updateDrawableSize() } } }

    private let metalLayer = CAMetalLayer()
    private var flakeCount = 0
    private var flakeBuffer: MTLBuffer?
    private var clumpBuffer: MTLBuffer?
    private let maxClumps = 8192
    private var clumpCursor = 0
    private var clumpsActiveUntil: Float = 0

    private var activeCount: Float = 0
    private var fallTime: Float = 0
    private var windOffset: Float = 0
    private let startTime = CACurrentMediaTime()
    private var lastStep = CACurrentMediaTime()
    private var needsClearFrame = false

    private var link: AnyObject?      // CADisplayLink on macOS 14+
    private var timer: Timer?         // fallback on macOS 13
    private var running = false

    /// Maximum flakes per 1000 pt of screen width (at heaviest snowfall + "Bury my desktop").
    static let flakesPer1000: Float = 3400
    static let maxBoost: Float = 2.5

    override init(frame: NSRect) {
        super.init(frame: frame)
        metalLayer.device = GPU.device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.framebufferOnly = true
        metalLayer.maximumDrawableCount = 2
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer = metalLayer
        wantsLayer = true
        autoresizingMask = [.width, .height]

        let maxFlakes = Int(Float(frame.width) / 1000 * Self.flakesPer1000 * Self.maxBoost)
        buildFlakes(count: max(500, maxFlakes))
        clumpBuffer = GPU.device?.makeBuffer(length: MemoryLayout<Clump>.stride * maxClumps, options: .storageModeShared)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // MARK: Setup

    private func buildFlakes(count: Int) {
        var rng = SystemRandomNumberGenerator()
        flakeCount = count
        let flakes = (0..<count).map { _ in
            let far = Float.random(in: 0...1, using: &rng) < 0.7
            return Flake(
                base: SIMD2(.random(in: 0...1), .random(in: 0...1)),
                speed: far ? .random(in: 32...55) : .random(in: 60...100),
                size: far ? .random(in: 3.5...6) : .random(in: 7...12),
                alpha: far ? .random(in: 0.4...0.7) : .random(in: 0.75...1),
                depth: far ? .random(in: 0.45...0.6) : .random(in: 0.9...1.1),
                swayAmp: far ? .random(in: 3...8) : .random(in: 6...16),
                swayFreq: .random(in: 0.5...1.2),
                swayPhase: .random(in: 0...(2 * .pi))
            )
        }
        flakeBuffer = GPU.device?.makeBuffer(bytes: flakes, length: MemoryLayout<Flake>.stride * flakes.count, options: .storageModeShared)
    }

    /// Keep floats small (precision) by folding elapsed time back into each flake's start values.
    private func rebaseIfNeeded() {
        guard fallTime > 600 || abs(windOffset) > 20000 else { return }
        let H = Double(bounds.height) + 60, W = Double(bounds.width) + 60
        guard let flakes = flakeBuffer?.contents().bindMemory(to: Flake.self, capacity: flakeCount) else { return }
        for i in 0..<flakeCount {
            var f = flakes[i]
            let y = (Double(f.base.y) * H + Double(fallTime) * Double(f.speed)) / H
            let x = (Double(f.base.x) * W + Double(windOffset) * Double(f.depth)) / W
            f.base = SIMD2(Float(y - floor(y)), Float(x - floor(x)))
            f.swayPhase = Float(fmod(Double(f.swayPhase) + Double(fallTime) * Double(f.swayFreq), 2 * .pi))
            flakes[i] = f
        }
        fallTime = 0
        windOffset = 0
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateDrawableSize()
        wake()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? 2
        let resolutionScale = scale >= 2 ? self.resolutionScale : 1
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: max(1, bounds.width * scale * resolutionScale),
                                         height: max(1, bounds.height * scale * resolutionScale))
    }

    // MARK: Clumps (snow falling off windows)

    func addClumps(_ items: [FallingPiece]) {
        guard let buffer = clumpBuffer else { return }
        let now = Float(CACurrentMediaTime() - startTime)
        let ptr = buffer.contents().bindMemory(to: Clump.self, capacity: maxClumps)
        for it in items {
            ptr[clumpCursor] = Clump(p0: SIMD2(Float(it.p.x), Float(it.p.y)), v0: SIMD2(Float(it.v.dx), Float(it.v.dy)),
                                     t0: now + Float(it.delay), life: Float(it.life), size: Float(it.size), gravity: Float(it.gravity),
                                     kind: it.kind.rawValue, height: Float(it.height), spin: Float(it.spin), seed: Float(it.seed))
            clumpCursor = (clumpCursor + 1) % maxClumps
            clumpsActiveUntil = max(clumpsActiveUntil, now + Float(it.delay + it.life))
        }
        wake()
    }

    // MARK: Render loop

    func wake() {
        guard window != nil, !isShutDown else { return }
        lastStep = CACurrentMediaTime()
        if !running { needsClearFrame = true }
        running = true
        updateLoopRate()
    }

    private func updateLoopRate() {
        guard !isShutDown else { return }
        let fps = Float(framesPerSecond)
        if #available(macOS 14.0, *) {
            timer?.invalidate(); timer = nil
            if link == nil, window != nil {
                let l = displayLink(target: self, selector: #selector(step))
                l.add(to: .main, forMode: .common)
                link = l
            }
            if let l = link as? CADisplayLink {
                l.preferredFrameRateRange = CAFrameRateRange(minimum: fps, maximum: fps, preferred: fps)
                l.isPaused = !running
            }
        } else {
            timer?.invalidate(); timer = nil
            if running {
                let t = Timer(timeInterval: 1.0 / Double(fps), repeats: true) { [weak self] _ in self?.step() }
                t.tolerance = 0.002
                RunLoop.main.add(t, forMode: .common)
                timer = t
            }
        }
    }

    /// Stops for good. The display link holds on to this view, so without this a replaced overlay
    /// would never be freed and would keep drawing out of sight.
    func shutDown() {
        running = false
        if #available(macOS 14.0, *) { (link as? CADisplayLink)?.invalidate() }
        link = nil
        timer?.invalidate(); timer = nil
        isShutDown = true
    }
    private var isShutDown = false

    private func sleep() {
        running = false
        if #available(macOS 14.0, *) { (link as? CADisplayLink)?.isPaused = true }
        timer?.invalidate(); timer = nil
    }

    @objc private func step() {
        let t = CACurrentMediaTime()
        let dt = Float(min(0.25, t - lastStep))
        lastStep = t
        let now = Float(t - startTime)

        let target = isVisible ? min(targetActive, Float(flakeCount)) : 0
        // Ease the number of flakes towards the target (~2 s).
        let delta = target - activeCount
        activeCount += delta * min(1, dt * 1.5)
        if abs(delta) < 1 { activeCount = target }

        fallTime += dt * speedScale
        windOffset += dt * windSpeed
        rebaseIfNeeded()

        let clumpsActive = isVisible && now < clumpsActiveUntil
        let hasWork = activeCount >= 0.5 || clumpsActive
        if !hasWork && !needsClearFrame {
            render(now: now, clumps: false)   // final clear frame
            sleep()
            PerfStats.frameLoopStopped()
            return
        }
        needsClearFrame = false
        let r0 = CACurrentMediaTime()
        render(now: now, clumps: clumpsActive)
        PerfStats.frame(expectedInterval: 1.0 / Double(framesPerSecond), renderTime: CACurrentMediaTime() - r0)
    }

    private func render(now: Float, clumps: Bool) {
        guard let queue = GPU.queue, let pipes = GPU.pipelines,
              let drawable = metalLayer.nextDrawable(),
              let cmd = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }

        var u = Uniforms(viewSize: SIMD2(Float(bounds.width), Float(bounds.height)),
                         fallTime: fallTime, windOffset: windOffset, sizeScale: sizeScale, alphaScale: 1,
                         pointScale: Float(metalLayer.drawableSize.width / max(1, bounds.width)), now: now, margin: 30, activeCount: activeCount,
                         look: look.number, strength: strength, fill: SIMD4(tint.fill, 1), deep: SIMD4(tint.deep, 1))
        enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        let count = Int(ceil(activeCount))
        if count > 0, let fb = flakeBuffer {
            enc.setRenderPipelineState(pipes.flake)
            enc.setVertexBuffer(fb, offset: 0, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        }
        if clumps, let cb = clumpBuffer {
            enc.setRenderPipelineState(pipes.clump)
            enc.setVertexBuffer(cb, offset: 0, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
            enc.drawPrimitives(type: .point, vertexStart: 0, vertexCount: maxClumps)
        }
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}
