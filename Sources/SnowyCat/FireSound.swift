import AVFoundation

/// Crackling-fire ambience, synthesised once (no audio files): a soft low rumble plus random
/// pops and the occasional bigger snap, rendered into a 24-second loop. The audio engine only
/// runs while the sound is actually wanted, so it costs nothing when muted.
final class FireSound {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?
    private var playing = false

    init() {
        engine.attach(player)
    }

    /// volume 0…1 (perceptual). Pass 0 or active=false to stop the engine.
    func update(active: Bool, volume: Double) {
        let want = active && volume > 0.001
        player.volume = Float(volume * volume) * 0.9
        if want == playing { return }
        playing = want
        if want { start() } else { stop() }
    }

    private func start() {
        if buffer == nil { buffer = Self.render(format: engine.outputNode.outputFormat(forBus: 0)) }
        guard let buffer else { return }
        engine.connect(player, to: engine.mainMixerNode, format: buffer.format)
        do {
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            player.play()
        } catch {
            playing = false
        }
    }

    private func stop() {
        player.stop()
        engine.stop()
    }

    private static func render(format out: AVAudioFormat) -> AVAudioPCMBuffer? {
        let rate = out.sampleRate > 0 ? out.sampleRate : 44_100
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return nil }
        let seconds = 24.0, fade = Int(rate * 1.0)
        let n = Int(rate * seconds) + fade
        var l = [Float](repeating: 0, count: n), r = [Float](repeating: 0, count: n)

        var seed: UInt64 = 0x5eed
        func rnd() -> Float { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Float(seed >> 40) / Float(1 << 24) }

        // Low rumble: brown noise, low-passed, slowly breathing.
        var brown: Float = 0, lp: Float = 0
        for i in 0..<n {
            brown = (brown + (rnd() * 2 - 1) * 0.02) * 0.998
            lp += (brown - lp) * 0.02
            let breathe = 0.8 + 0.2 * sinf(Float(i) / Float(rate) * 0.9)
            l[i] = lp * 0.9 * breathe; r[i] = l[i]
        }
        // Pops: noise bursts with fast decay, high-passed for crispness; clustered in time.
        var t = 0.0
        while t < Double(n) / rate {
            let busy = rnd() < 0.25
            t += Double(busy ? 0.02 + rnd() * 0.08 : 0.08 + rnd() * 0.45)
            let start = Int(t * rate)
            let big = rnd() < 0.07
            let amp = big ? 0.35 + rnd() * 0.3 : 0.05 + rnd() * 0.2
            let decay = Float(rate) * (big ? 0.012 + rnd() * 0.02 : 0.0015 + rnd() * 0.004)
            let length = Int(decay * 6)
            let pan = rnd()
            var prev: Float = 0, low: Float = 0
            for k in 0..<length where start + k < n {
                let white = rnd() * 2 - 1
                low += (white - low) * (big ? 0.35 : 0.8)
                let hp = low - prev; prev = low
                let s = hp * amp * expf(-Float(k) / decay)
                l[start + k] += s * (1.2 - pan * 0.4); r[start + k] += s * (0.8 + pan * 0.4)
            }
        }
        // Make the loop seamless: crossfade the tail into the head.
        let loopLen = n - fade
        for i in 0..<fade {
            let a = Float(i) / Float(fade)
            l[i] = l[i] * a + l[loopLen + i] * (1 - a)
            r[i] = r[i] * a + r[loopLen + i] * (1 - a)
        }
        guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(loopLen)) else { return nil }
        buf.frameLength = AVAudioFrameCount(loopLen)
        // Soft-clip so the big snaps never get harsh.
        for i in 0..<loopLen {
            buf.floatChannelData![0][i] = tanhf(l[i] * 1.3) * 0.8
            buf.floatChannelData![1][i] = tanhf(r[i] * 1.3) * 0.8
        }
        return buf
    }
}
