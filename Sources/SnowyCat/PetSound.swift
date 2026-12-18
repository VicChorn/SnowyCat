import AVFoundation

/// Synthesised pet sounds: a soft, short "mew" (harmonic voice through moving vowel formants)
/// and a looping purr (low rumble pulsed ~24 times a second, swelling with each breath).
/// The engine only runs while something is playing.
final class PetSound {
    private let engine = AVAudioEngine()
    private let meowPlayer = AVAudioPlayerNode()
    private let purrPlayer = AVAudioPlayerNode()
    private var meows: [AVAudioPCMBuffer] = []
    private var purr: AVAudioPCMBuffer?
    private var format: AVAudioFormat?
    private var purring = false
    private var stopTimer: Timer?
    private let voice: PetVoice

    init(voice: PetVoice) {
        self.voice = voice
        engine.attach(meowPlayer)
        engine.attach(purrPlayer)
    }

    func meow(volume: Double) {
        guard volume > 0.001, prepare() else { return }
        meowPlayer.volume = Float(volume * volume)
        if let b = meows.randomElement() {
            meowPlayer.scheduleBuffer(b, at: nil, options: .interrupts)
            meowPlayer.play()
        }
        scheduleStop(after: voice.meowLength + 0.6)
    }

    func setPurring(_ on: Bool, volume: Double) {
        let want = on && volume > 0.001
        purrPlayer.volume = Float(volume * volume) * 0.8
        guard want != purring else { return }
        purring = want
        if want {
            guard prepare(), let purr else { purring = false; return }
            purrPlayer.scheduleBuffer(purr, at: nil, options: .loops)
            purrPlayer.play()
            stopTimer?.invalidate()
        } else {
            purrPlayer.stop()
            scheduleStop(after: 1)
        }
    }

    private func prepare() -> Bool {
        if format == nil {
            let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
            guard let f = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 44_100, channels: 1) else { return false }
            format = f
            if voice.kind == .dog {
                meows = [0.95, 1.0, 1.06].compactMap { Self.renderBark(format: f, voice: voice, pitchScale: $0) }
                purr = Self.renderPant(format: f, voice: voice)
            } else if voice.kind == .bear {
                meows = [0.94, 1.0, 1.08].compactMap { Self.renderGrowl(format: f, voice: voice, pitchScale: $0) }
                purr = Self.renderHum(format: f, voice: voice)
            } else {
                meows = [0.95, 1.0, 1.08].compactMap { Self.renderMeow(format: f, voice: voice, pitchScale: $0) }
                purr = Self.renderPurr(format: f, voice: voice)
            }
            engine.connect(meowPlayer, to: engine.mainMixerNode, format: f)
            engine.connect(purrPlayer, to: engine.mainMixerNode, format: f)
        }
        if !engine.isRunning {
            do { try engine.start() } catch { return false }
        }
        return true
    }

    private func scheduleStop(after seconds: Double) {
        stopTimer?.invalidate()
        stopTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self, !self.purring else { return }
            self.meowPlayer.stop()
            self.engine.stop()
        }
    }

    // MARK: Synthesis

    /// Two-pole resonator (band-pass) used for vowel formants.
    private struct Resonator {
        var y1 = 0.0, y2 = 0.0
        mutating func run(_ x: Double, freq: Double, bw: Double, rate: Double) -> Double {
            let r = exp(-.pi * bw / rate)
            let a1 = 2 * r * cos(2 * .pi * freq / rate), a2 = -r * r
            let y = (1 - r) * x + a1 * y1 + a2 * y2
            y2 = y1; y1 = y
            return y
        }
    }

    private static func renderMeow(format: AVAudioFormat, voice: PetVoice, pitchScale: Double) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let n = Int(rate * voice.meowLength)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        var phase = 0.0
        var f1 = Resonator(), f2 = Resonator(), f3 = Resonator()
        var out = [Double](repeating: 0, count: n)
        var seed: UInt64 = 99
        func noise() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) * 2 - 1 }
        for i in 0..<n {
            let t = Double(i) / Double(n)
            // pitch: rise then fall ("mi-aaow")
            let shape = t < 0.3 ? 1 + 0.3 * (t / 0.3) : 1.3 - 0.45 * ((t - 0.3) / 0.7)
            let f0 = voice.meowPitch * pitchScale * shape * (1 + 0.012 * sin(2 * .pi * 6 * Double(i) / rate))
            phase += f0 / rate
            if phase > 1 { phase -= 1 }
            var src = 0.0
            for k in 1...10 { src += sin(2 * .pi * Double(k) * phase) / Double(k) }
            src += noise() * 0.08
            // vowel: "i" → "a" → "o"
            let v1 = t < 0.35 ? 450 + 550 * (t / 0.35) : 1000 - 350 * ((t - 0.35) / 0.65)
            let v2 = t < 0.35 ? 2400 - 800 * (t / 0.35) : 1600 - 500 * ((t - 0.35) / 0.65)
            let s = f1.run(src, freq: v1, bw: 160, rate: rate) * 1.0
                  + f2.run(src, freq: v2, bw: 220, rate: rate) * 0.6
                  + f3.run(src, freq: 3200, bw: 400, rate: rate) * 0.15
            let env = min(1, t / 0.08) * min(1, (1 - t) / 0.35)
            out[i] = s * env
        }
        let peak = max(out.map(abs).max() ?? 1, 1e-6)
        for i in 0..<n { buf.floatChannelData![0][i] = Float(out[i] / peak * 0.55) }
        return buf
    }

    /// "Woof woof": two short, bright barks.
    private static func renderBark(format: AVAudioFormat, voice: PetVoice, pitchScale: Double) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let one = 0.16, gap = 0.1
        let n = Int(rate * (one * 2 + gap + 0.05))
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        var out = [Double](repeating: 0, count: n)
        var seed: UInt64 = 5
        func noise() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) * 2 - 1 }
        for (k, start) in [0.0, one + gap].enumerated() {
            var phase = 0.0
            var f1 = Resonator(), f2 = Resonator()
            let s0 = Int(start * rate), len = Int(one * rate)
            let pitch = voice.meowPitch * pitchScale * (k == 0 ? 1 : 0.94)
            for i in 0..<len where s0 + i < n {
                let t = Double(i) / Double(len)
                let f0 = pitch * (1.15 - 0.45 * t)
                phase += f0 / rate
                if phase > 1 { phase -= 1 }
                var src = 0.0
                for h in 1...8 { src += sin(2 * .pi * Double(h) * phase) / Double(h) }
                src += noise() * 0.35
                let v = f1.run(src, freq: 700 - 200 * t, bw: 200, rate: rate) + 0.7 * f2.run(src, freq: 1500 - 300 * t, bw: 300, rate: rate)
                let env = min(1, t / 0.06) * exp(-t * 3.2)
                out[s0 + i] += v * env
            }
        }
        let peak = max(out.map(abs).max() ?? 1, 1e-6)
        for i in 0..<n { buf.floatChannelData![0][i] = Float(out[i] / peak * 0.5) }
        return buf
    }

    /// A small, friendly bear "hrrm-hm!": a low rolled voice that rises, then a little bounce.
    private static func renderGrowl(format: AVAudioFormat, voice: PetVoice, pitchScale: Double) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let n = Int(rate * voice.meowLength)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        var out = [Double](repeating: 0, count: n)
        var seed: UInt64 = 21
        func noise() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) * 2 - 1 }
        var phase = 0.0
        var f1 = Resonator(), f2 = Resonator()
        for i in 0..<n {
            let t = Double(i) / Double(n)
            let time = Double(i) / rate
            // two syllables: a long rising "hrrm" and a short higher "hm"
            let second = t > 0.62
            let st = second ? (t - 0.62) / 0.38 : t / 0.62
            let f0 = voice.meowPitch * pitchScale * (second ? 1.35 - 0.15 * st : 0.9 + 0.35 * st)
            phase += f0 / rate
            if phase > 1 { phase -= 1 }
            var src = 0.0
            for k in 1...12 { src += sin(2 * .pi * Double(k) * phase) / Double(k) }
            src += noise() * 0.12
            let roll = second ? 1 : 0.65 + 0.35 * sin(2 * .pi * 26 * time)   // the rolled "rr"
            let v = f1.run(src, freq: 520 + 120 * st, bw: 180, rate: rate) + 0.55 * f2.run(src, freq: 1050, bw: 260, rate: rate)
            let env = second ? min(1, st / 0.15) * min(1, (1 - st) / 0.5)
                             : min(1, st / 0.12) * min(1, (1 - st) / 0.12)
            out[i] = v * env * roll
        }
        let peak = max(out.map(abs).max() ?? 1, 1e-6)
        for i in 0..<n { buf.floatChannelData![0][i] = Float(out[i] / peak * 0.55) }
        return buf
    }

    /// A contented closed-mouth hum ("mmm…"), swelling with each breath.
    private static func renderHum(format: AVAudioFormat, voice: PetVoice) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let breath = 1 / voice.purrRate * 2.4
        let n = Int(rate * breath * 2)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        var out = [Double](repeating: 0, count: n)
        var phase = 0.0
        var f1 = Resonator()
        for i in 0..<n {
            let time = Double(i) / rate
            let b = (time / breath).truncatingRemainder(dividingBy: 1)
            let f0 = voice.meowPitch * (0.72 + 0.05 * sin(.pi * b))
            phase += f0 / rate
            if phase > 1 { phase -= 1 }
            var src = 0.0
            for k in 1...6 { src += sin(2 * .pi * Double(k) * phase) / Double(k * k) }
            let env = pow(sin(.pi * b), 2)          // silent at the loop point: no click
            out[i] = f1.run(src, freq: 300, bw: 220, rate: rate) * env
        }
        let peak = max(out.map(abs).max() ?? 1, 1e-6)
        for i in 0..<n { buf.floatChannelData![0][i] = Float(out[i] / peak * 0.45) }
        return buf
    }

    /// Happy panting: breathy noise puffs, in and out.
    private static func renderPant(format: AVAudioFormat, voice: PetVoice) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let n = Int(rate * 2.0)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        var seed: UInt64 = 13
        func noise() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) * 2 - 1 }
        var r1 = Resonator(), r2 = Resonator()
        var out = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let time = Double(i) / rate
            let p = (time * voice.purrRate * 2).truncatingRemainder(dividingBy: 1)   // in, out, in, out…
            let inhale = Int(time * voice.purrRate * 2) % 2 == 0
            let env = sin(.pi * p) * (inhale ? 0.55 : 1)
            let x = noise()
            let v = r1.run(x, freq: inhale ? 1900 : 1300, bw: 900, rate: rate) + 0.5 * r2.run(x, freq: 3000, bw: 1200, rate: rate)
            out[i] = v * env * env
        }
        let peak = max(out.map(abs).max() ?? 1, 1e-6)
        for i in 0..<n { buf.floatChannelData![0][i] = Float(out[i] / peak * 0.35) }
        return buf
    }

    private static func renderPurr(format: AVAudioFormat, voice: PetVoice) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let breath = 2.6                              // seconds per in+out breath
        let n = Int(rate * breath * 2)                // two breaths, loops cleanly
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        var seed: UInt64 = 7
        func noise() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) * 2 - 1 }
        var lp1 = 0.0, lp2 = 0.0
        var out = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let time = Double(i) / rate
            lp1 += (noise() - lp1) * 0.03
            lp2 += (lp1 - lp2) * 0.05
            let pulsePhase = (time * voice.purrRate).truncatingRemainder(dividingBy: 1)
            let pulse = exp(-pulsePhase * 5)
            let b = (time / breath).truncatingRemainder(dividingBy: 1)
            let breathEnv = b < 0.45 ? 0.55 + 0.25 * sin(.pi * b / 0.45) : 0.75 + 0.25 * sin(.pi * (b - 0.45) / 0.55)
            let gap = min(1, abs(b - 0.45) / 0.04)    // tiny pause when the breath turns
            let tone = sin(2 * .pi * voice.purrRate * 2 * time) * 0.15
            out[i] = (lp2 * 6 + tone) * pulse * breathEnv * gap
        }
        let peak = max(out.map(abs).max() ?? 1, 1e-6)
        for i in 0..<n { buf.floatChannelData![0][i] = Float(out[i] / peak * 0.5) }
        return buf
    }
}
