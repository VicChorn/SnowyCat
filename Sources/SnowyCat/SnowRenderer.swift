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

struct Flake { float2 base; float speed; float size; float alpha; float depth; float swayAmp; float swayFreq; float swayPhase; float pad; };
struct Clump { float2 p0; float2 v0; float t0; float life; float size; float pad; };
struct Uniforms { float2 viewSize; float fallTime; float windOffset; float sizeScale; float alphaScale; float pointScale; float now; float margin; float activeCount; };
struct VOut { float4 position [[position]]; float pointSize [[point_size]]; float alpha; };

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
    o.position = toClip(float2(x, y), u.viewSize);
    o.pointSize = f.size * u.sizeScale * u.pointScale;
    o.alpha = f.alpha * u.alphaScale * fade;
    return o;
}

vertex VOut clumpVertex(uint vid [[vertex_id]], constant Clump *clumps [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    Clump c = clumps[vid];
    float age = u.now - c.t0;
    VOut o;
    if (age < 0 || age > c.life) { o.position = float4(-2, -2, 0, 1); o.pointSize = 0; o.alpha = 0; return o; }
    float2 p = c.p0 + c.v0 * age + float2(0, -700.0 * age * age);
    o.position = toClip(p, u.viewSize);
    o.pointSize = c.size * u.pointScale;
    o.alpha = 1.0 - smoothstep(c.life * 0.6, c.life, age);
    return o;
}

fragment float4 softDot(VOut in [[stage_in]], float2 pc [[point_coord]]) {
    float r = length(pc - 0.5) * 2.0;
    float a = (1.0 - smoothstep(0.35, 1.0, r)) * in.alpha;
    return float4(a, a, a, a);   // premultiplied white
}
"""

private struct Flake {
    var base: SIMD2<Float>
    var speed: Float, size: Float, alpha: Float, depth: Float
    var swayAmp: Float, swayFreq: Float, swayPhase: Float, pad: Float = 0
}

private struct Clump {
    var p0: SIMD2<Float>, v0: SIMD2<Float>
    var t0: Float, life: Float, size: Float, pad: Float = 0
}

private struct Uniforms {
    var viewSize: SIMD2<Float>
    var fallTime: Float, windOffset: Float, sizeScale: Float, alphaScale: Float
    var pointScale: Float, now: Float, margin: Float, activeCount: Float
}

private enum GPU {
    static let device = MTLCreateSystemDefaultDevice()
    static let queue = device?.makeCommandQueue()
    static let pipelines: (flake: MTLRenderPipelineState, clump: MTLRenderPipelineState)? = {
        guard let device, let lib = try? device.makeLibrary(source: shaderSource, options: nil) else { return nil }
        func make(_ vertex: String) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: vertex)
            d.fragmentFunction = lib.makeFunction(name: "softDot")
            let a = d.colorAttachments[0]!
            a.pixelFormat = .bgra8Unorm
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .one
            a.sourceAlphaBlendFactor = .one
            a.destinationRGBBlendFactor = .oneMinusSourceAlpha
            a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let f = make("flakeVertex"), let c = make("clumpVertex") else { return nil }
        return (f, c)
    }()
}

final class SnowRenderer: NSView {
    // Targets set from settings
    var targetActive: Float = 0
    var sizeScale: Float = 1
    var speedScale: Float = 1
    var windSpeed: Float = 0          // points per second (near flakes)
    var framesPerSecond = 30 { didSet { updateLoopRate() } }
    var isVisible = true { didSet { wake() } }
    /// 1 = full resolution; 0.5 = half (Battery saver). Flakes are soft dots, so it looks nearly the same
    /// while the GPU and the window compositor touch 4× fewer pixels.
    var resolutionScale: CGFloat = 1 { didSet { if resolutionScale != oldValue { updateDrawableSize() } } }

    private let metalLayer = CAMetalLayer()
    private var flakes: [Flake] = []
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
        flakes = (0..<count).map { _ in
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
        for i in flakes.indices {
            var f = flakes[i]
            let y = (Double(f.base.y) * H + Double(fallTime) * Double(f.speed)) / H
            let x = (Double(f.base.x) * W + Double(windOffset) * Double(f.depth)) / W
            f.base = SIMD2(Float(y - floor(y)), Float(x - floor(x)))
            f.swayPhase = Float(fmod(Double(f.swayPhase) + Double(fallTime) * Double(f.swayFreq), 2 * .pi))
            flakes[i] = f
        }
        fallTime = 0
        windOffset = 0
        flakeBuffer?.contents().copyMemory(from: flakes, byteCount: MemoryLayout<Flake>.stride * flakes.count)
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
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: max(1, bounds.width * scale * resolutionScale),
                                         height: max(1, bounds.height * scale * resolutionScale))
    }

    // MARK: Clumps (snow falling off windows)

    /// p0/v0 in view coordinates (origin bottom-left).
    func addClumps(_ items: [(p0: CGPoint, v0: CGVector, delay: Float, life: Float, size: Float)]) {
        guard let buffer = clumpBuffer else { return }
        let now = Float(CACurrentMediaTime() - startTime)
        let ptr = buffer.contents().bindMemory(to: Clump.self, capacity: maxClumps)
        for it in items {
            ptr[clumpCursor] = Clump(p0: SIMD2(Float(it.p0.x), Float(it.p0.y)), v0: SIMD2(Float(it.v0.dx), Float(it.v0.dy)),
                                     t0: now + it.delay, life: it.life, size: it.size)
            clumpCursor = (clumpCursor + 1) % maxClumps
            clumpsActiveUntil = max(clumpsActiveUntil, now + it.delay + it.life)
        }
        wake()
    }

    // MARK: Render loop

    func wake() {
        guard window != nil else { return }
        lastStep = CACurrentMediaTime()
        if !running { needsClearFrame = true }
        running = true
        updateLoopRate()
    }

    private func updateLoopRate() {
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

        let target = isVisible ? min(targetActive, Float(flakes.count)) : 0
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
                         pointScale: Float(metalLayer.drawableSize.width / max(1, bounds.width)), now: now, margin: 30, activeCount: activeCount)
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
