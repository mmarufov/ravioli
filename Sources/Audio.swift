import AVFoundation
import Synchronization
import simd

private let sampleRate: Float = 48_000
private let angularStep: Float = 2 * .pi / sampleRate

private struct Noise {
    var seed: UInt32

    @inline(__always) mutating func next() -> Float {
        seed ^= seed << 13
        seed ^= seed >> 17
        seed ^= seed << 5
        return Float(Int32(bitPattern: seed)) * (1.0 / 2_147_483_648)
    }
}

// Each event is assembled on the main thread from delayed modes and short
// bursts of band-limited noise. Voices own their own noise so that stealing
// a slot never changes the sound of the remaining voices.
private struct Voice {
    var gain = V.zero
    var delay = 0, remaining = 0
    var attack: Float = 0, decay: Float = 0, envelope: Float = 0
    var phase: Float = 0, step: Float = 0, bend: Float = 0
    var bendDecay: Float = 1
    var sustain = 0
    var noise = Noise(seed: 1)
    var low: Float = 0, high: Float = 0
    var cutoff: Float = 0

    mutating func mix(
        _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>,
        _ count: Int, _ stride: Int
    ) {
        let begin = min(delay, count)
        delay -= begin
        let frames = min(count - begin, remaining)
        remaining -= frames
        for i in begin..<(begin + frames) {
            let mono: Float
            if cutoff > 0 {
                low += cutoff * (noise.next() - low)
                high += 0.16 * cutoff * (low - high)
                mono = low - high
            } else {
                mono = sinf(phase)
                phase += step
                if phase > 2 * .pi { phase -= 2 * .pi }
                step += bend
                bend *= bendDecay
            }
            envelope += (1 - envelope) * attack
            let sample = gain * (mono * envelope)
            if sustain > 0 { sustain -= 1 } else { gain *= decay }
            left[i * stride] += sample.x
            right[i * stride] += sample.y
        }
    }
}

// Single audio-thread owner. A pair of wind bands, rain and distant insects
// share the same weather envelopes as the foreground. Three unequal taps
// return a progressively darker, crossed stereo reflection from the banks.
private struct SoundField {
    var a = Noise(seed: 0xeef020)
    var b = Noise(seed: 0x99c94b)
    var air = V.zero, low = V.zero, floor = V.zero, spray = V.zero
    var reflected = V.zero
    var insects = V.zero
    var breeze: Float = 0, pulse: Float = 0
    var level: Float = 0, rain: Float = 0, dusk: Float = 0
    var index = 0
    let delay = UnsafeMutableBufferPointer<V>.allocate(capacity: 4096)
    let voices = UnsafeMutableBufferPointer<Voice>.allocate(capacity: 96)
    var active = 0

    init() {
        voices.initialize(repeating: Voice())
        delay.initialize(repeating: .zero)
    }

    func dispose() {
        delay.deinitialize()
        delay.deallocate()
        voices.deinitialize()
        voices.deallocate()
    }

    mutating func admit(_ voice: Voice) {
        if active < voices.count {
            voices[active] = voice
            active += 1
        } else {
            // Preserve the onset of an important sound in a dense shower.
            var quietest = min(0.000001, length_squared(voice.gain))
            var index = -1
            for i in 0..<active {
                let power = length_squared(voices[i].gain)
                if power < quietest {
                    quietest = power
                    index = i
                }
            }
            if index >= 0 { voices[index] = voice }
        }
    }

    mutating func mix(
        _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>,
        _ count: Int, _ stride: Int, _ weather: V, _ muted: Bool
    ) {
        for i in 0..<count {
            left[i * stride] = 0
            right[i * stride] = 0
        }
        var v = 0
        while v < active {
            voices[v].mix(left, right, count, stride)
            if voices[v].remaining == 0 {
                active -= 1
                voices[v] = voices[active]
            } else {
                v += 1
            }
        }
        for i in 0..<count {
            let f = i * stride
            level = muted ? max(0, level - 1.0 / 1440) : min(1, level + 1.0 / 4800)
            rain += (weather.x - rain) * 0.000055
            dusk += (weather.y - dusk) * 0.000028

            let white = V(a.next(), b.next())
            air += 0.071 * (white - air)
            low += 0.018 * (air - low)
            floor += 0.004 * (low - floor)
            spray += 0.44 * (white - spray)
            breeze += angularStep * 0.092
            if breeze >= 2 * .pi { breeze -= 2 * .pi }
            let gust = 0.91 + 0.17 * sinf(breeze) + 0.07 * cosf(3 * breeze)
            var ambient = (low - floor) * (0.052 * gust)
            ambient += (air - low) * (0.013 + rain * 0.057)
            ambient += (spray - air) * (rain * 0.030 * gust)
            // A lightly excited narrow resonator, rhythmically gated after dusk.
            pulse += angularStep * 17
            if pulse >= 2 * .pi { pulse -= 2 * .pi }
            insects = V(
                0.912 * insects.x - 0.384 * insects.y + white.y * 0.1,
                0.384 * insects.x + 0.912 * insects.y)
            let gate = max(0, sinf(breeze * 4) - 0.1)
            ambient += V(0.0028, 0.0014) * (dusk * gate * (1 + cosf(pulse)) * insects.x)

            let dry = V(left[f], right[f])
            let early = delay[(index - 1031) & 4095]
            let late = delay[(index - 2137) & 4095]
            let far = delay[(index - 3767) & 4095]
            let diffuse = V(early.y, early.x) * 0.38 + late * 0.29 + V(-far.y, far.x) * 0.31
            reflected += (diffuse - reflected) * 0.33
            delay[index] = dry + reflected * 0.72
            index = (index + 1) & 4095

            let x = (dry + reflected * 0.52 + ambient) * (level * 1.88)
            // Smooth, bounded overload protection with a linear small-signal region.
            let out = x / (1 + 1.4 * x * x).squareRoot()
            left[f] = out.x
            right[f] = out.y
        }
    }
}

// Single producer, single consumer. The native source node and the offline
// capture path consume exactly the same packets. No locks, files or dynamic
// voice allocation in the render loop.
private final class SoundBus: @unchecked Sendable {
    let read = Atomic<Int>(0), write = Atomic<Int>(0)
    let weather = Atomic<UInt32>(0), muted = Atomic<Bool>(false)
    let ring = UnsafeMutableBufferPointer<Voice>.allocate(capacity: 256)
    let field = UnsafeMutablePointer<SoundField>.allocate(capacity: 1)

    init() {
        ring.initialize(repeating: Voice())
        field.initialize(to: SoundField())
    }

    deinit {
        field.pointee.dispose()
        field.deinitialize(count: 1)
        field.deallocate()
        ring.deinitialize()
        ring.deallocate()
    }

    func push(_ voice: Voice) {
        let w = write.load(ordering: .relaxed)
        let next = (w + 1) & 255
        guard next != read.load(ordering: .acquiring) else { return }
        ring[w] = voice
        write.store(next, ordering: .releasing)
    }

    func render(
        _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>,
        _ frames: Int, _ stride: Int
    ) {
        var r = read.load(ordering: .relaxed)
        let end = write.load(ordering: .acquiring)
        while r != end {
            field.pointee.admit(ring[r])
            r = (r + 1) & 255
        }
        read.store(r, ordering: .releasing)
        let w = weather.load(ordering: .relaxed)
        let target = V(Float(w & 0xffff), Float(w >> 16)) / 65535
        field.pointee.mix(left, right, frames, stride, target, muted.load(ordering: .relaxed))
    }
}

final class PondAudio {
    private let bus = SoundBus()
    private var engine: AVAudioEngine?
    private var source: AVAudioSourceNode?
    private var configurationObserver: NSObjectProtocol?
    private var rng = Noise(seed: 0x35a18e2)
    private var lastEvent = [String: Double]()
    private var offlineTime = 0.0

    var muted: Bool {
        get { bus.muted.load(ordering: .relaxed) }
        set { bus.muted.store(newValue, ordering: .relaxed) }
    }

    var isRunning: Bool { engine?.isRunning == true && source?.lastRenderTime != nil }

    deinit {
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        engine?.stop()
    }

    func start() {
        guard engine == nil else { return }
        let engine = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 2)!
        let node = AVAudioSourceNode(format: format) { [bus] _, _, frames, output in
            let buffers = UnsafeMutableAudioBufferListPointer(output)
            guard buffers.count == 2, let left = buffers[0].mData, let right = buffers[1].mData
            else { return kAudio_ParamError }
            bus.render(
                left.assumingMemoryBound(to: Float.self), right.assumingMemoryBound(to: Float.self),
                Int(frames), 1)
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
            self.engine = engine
            source = node
            // A hardware format change stops the graph. The main mixer
            // tracks the new output format when restarted off the I/O queue.
            configurationObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
            ) { [weak engine] _ in
                DispatchQueue.main.async { [weak engine] in
                    guard let engine, !engine.isRunning else { return }
                    do { try engine.start() } catch { fputs("Audio restart failed: \(error)\n", stderr) }
                }
            }
        } catch {
            fputs("Audio unavailable: \(error)\n", stderr)
        }
    }

    func offlineFrame() -> Data {
        precondition(engine == nil, "Live playback and offline rendering require separate instances")
        var samples = Data(count: 800 * 2 * MemoryLayout<Float>.size)
        samples.withUnsafeMutableBytes { raw in
            let left = raw.bindMemory(to: Float.self).baseAddress!
            bus.render(left, left + 1, 800, 2)
        }
        offlineTime += 1.0 / 60
        return samples
    }

    func setWeather(_ rain: Float, _ dusk: Float) {
        let a = UInt32(max(0, min(1, rain)) * 65535)
        let b = UInt32(max(0, min(1, dusk)) * 65535)
        bus.weather.store(a | (b << 16), ordering: .relaxed)
    }

    func sound(_ name: String, _ position: V, _ energy: Float) {
        guard energy > 0, !muted else { return }
        // Sustained jets can arrive on every physics tick. Ignore redundant
        // events before consuming random numbers or allocating voice slots.
        let interval: Double
        switch name {
        case "glide": interval = 0.045
        case "waterjet": interval = 0.072
        case "horn": interval = 0.20
        case "quack": interval = 0.115
        case "bounce": interval = 0.032
        default: interval = 0
        }
        if interval > 0 {
            let now = engine == nil ? offlineTime : ProcessInfo.processInfo.systemUptime
            guard now - (lastEvent[name] ?? -100) >= interval else { return }
            lastEvent[name] = now
        }
        let strength = min(1, energy)
        let pan = max(-0.83, min(0.83, position.x * 1.04))
        let distance = max(-0.5, min(0.5, position.y))
        let level = sqrt(strength) * (0.87 + 0.25 * distance)
        let stereo = (V(1 - pan, 1 + pan) * 0.5).squareRoot() * level
        let pitch = 1 + rng.next() * 0.09
        func random() -> Float { (rng.next() + 1) * 0.5 }

        // Frequencies in Hz, all envelope and delay values in milliseconds.
        // A nonzero cutoff selects a noise source. With a slur, rise is the
        // total fractional pitch shift, approached exponentially.
        func mode(
            _ hz: Float, _ volume: Float, _ tau: Float, at: Float = 0,
            attack: Float = 0.4, rise: Float = 0, cutoff: Float = 0,
            slur: Float = 0, hold: Float = 0
        ) {
            var v = Voice()
            v.gain = stereo * volume
            v.delay = Int(at * 48)
            v.sustain = Int(hold * 48)
            v.remaining = v.sustain + Int(7 * tau * 48)
            v.attack = 1 - expf(-1 / (attack * 48))
            v.decay = expf(-1 / (tau * 48))
            v.step = hz * angularStep
            if slur > 0 {
                v.bendDecay = expf(-1 / (slur * 48))
                v.bend = v.step * rise * (1 - v.bendDecay)
            } else {
                v.bend = v.step * rise / (tau * 48)
            }
            v.cutoff = cutoff
            v.noise.seed = rng.seed
            _ = rng.next()
            bus.push(v)
        }

        func scaleNote() -> Float {
            let notes: [Float] = [293.665, 329.628, 369.994, 440, 493.883, 587.33, 659.255]
            return notes[Int((pan + 0.84) * 4)]
        }

        // A mallet touch, a singing rim and a brief inharmonic shimmer.
        func strike(_ hz: Float, _ gain: Float, _ delay: Float, _ tail: Float) {
            mode(hz, 0.056 * gain, tail, at: delay, attack: 2.1)
            mode(hz * 2.014, 0.029 * gain, tail * 0.46, at: delay, attack: 1.5)
            mode(hz * 3.18, 0.014 * gain, tail * 0.23, at: delay + 1)
            mode(0, 0.071 * gain, 5, at: delay, cutoff: 0.32)
        }

        switch name {
        case "horn":
            // A breath of steam, then a pair of small wooden pipes.
            func toot(_ hz: Float, _ delay: Float, _ hold: Float, _ gain: Float) {
                mode(hz, 0.052 * gain, 30, at: delay, attack: 12, rise: 0.064, slur: 17, hold: hold)
                mode(hz * 2, 0.023 * gain, 20, at: delay, attack: 8, rise: 0.064, slur: 17, hold: hold)
                mode(hz * 3, 0.013 * gain, 14, at: delay, attack: 6, rise: 0.064, slur: 17, hold: hold)
                mode(0, 0.052 * gain, 34, at: delay, attack: 11, cutoff: 0.17, hold: hold)
            }
            let tune = 1 + (pitch - 1) * 0.21
            toot(207 * tune, 0, 72, 1)
            toot(276 * tune, 140, 56 + 62 * strength, 0.88)
        case "quack":
            // The rubber reed opens with a breath and falls as air escapes.
            // Give a firm squeeze a quieter answering squeak.
            func squeak(_ hz: Float, _ delay: Float, _ hold: Float, _ gain: Float) {
                mode(0, 0.082 * gain, 36, at: delay, attack: 8, cutoff: 0.27, hold: hold)
                for (i, level) in [Float(0.048), 0.043, 0.035, 0.017, 0.009].enumerated() {
                    let partial = Float(i + 1)
                    mode(
                        hz * partial, gain * level, 39 - partial * 3, at: delay + 8,
                        attack: 12, rise: -0.44, slur: 64, hold: hold)
                }
                mode(
                    hz * 2.12, 0.024 * gain, 30, at: delay + 11,
                    attack: 16, rise: -0.47, slur: 62, hold: hold)
            }
            let hz = (430 + strength * 97) * pitch
            squeak(hz, 0, 52 + random() * 25, 1)
            if strength >= 0.9 { squeak(hz * 1.09, 182, 28, 0.59) }
        case "bell", "note0", "note1", "note2", "note3":
            let melody:[Float]=[293.665,369.994,440,587.33]
            let hz = name.last?.wholeNumberValue.map { melody[$0] } ?? scaleNote()
            strike(hz, 1.05, 0, 440)
            mode(hz + 1.45, 0.023, 370, attack: 8)
            mode(hz * 0.5, 0.035, 290, attack: 11)
            mode(hz * 4.17, 0.023, 95, at: 4)
            mode(hz * 5.52, 0.012, 45, at: 1)
            mode(hz * 2.008, 0.021, 171, at: 136, attack: 3)
        case "bounce":
            let hz = pitch * (241 + strength * 84)
            mode(hz, 0.112, 61, attack: 1, rise: -0.55, slur: 29)
            mode(hz * 1.64, 0.056, 34, attack: 2, rise: -0.54, slur: 25)
            mode(hz * 2.89, 0.040, 17, rise: -0.44, slur: 15)
            mode(hz * 0.48, 0.054, 60, at: 27, attack: 12, rise: 0.45, slur: 48)
            mode(0, 0.15, 13, cutoff: 0.27)
            mode(0, 0.105, 39, at: 6, attack: 4, cutoff: 0.067)
        case "waterjet":
            mode(0, 0.18, 107, attack: 67, cutoff: 0.054)
            mode(0, 0.058, 92, attack: 42, cutoff: 0.31 + 0.28 * strength)
            for _ in 0...Int(5 * strength) {
                let hz = 252 + 1780 * powf(random(), 2)
                mode(
                    hz, 0.026 + 0.028 * random(), 6 + random() * 10, at: 89 * random(),
                    attack: 1.2, rise: 0.16)
            }
        case "star":
            let hz = scaleNote() * 2
            strike(hz, 0.90, 0, 142)
            strike(hz * 1.5, 0.75, 78, 218)
        case "victory":
            // A short D major phrase settles back onto the bell scale.
            strike(440, 0.86, 0, 206)
            strike(587.33, 0.92, 104, 202)
            strike(739.99, 0.86, 208, 242)
            strike(880, 0.87, 335, 274)
            strike(1174.66, 0.82, 554, 510)
            mode(293.665, 0.051, 423, at: 554, attack: 36)
            mode(440, 0.027, 413, at: 554, attack: 29)
        case "glide":
            // A held gesture arrives in spaced ticks. Overlap broad swells
            // across them so the movement has a continuous, soft edge.
            mode(0, 0.17, 149, attack: 94, cutoff: 0.028 + 0.043 * strength)
            mode(0, 0.032, 126, attack: 89, cutoff: 0.33)
            for _ in 0...Int(strength * 3) {
                let hz = 440 + 2050 * powf(random(), 1.7)
                mode(
                    hz, 0.018 + 0.042 * random(), 3.5 + 7 * random(),
                    at: random() * 112, rise: 0.12)
            }
        case "rain":
            let time = random() * 13
            mode(0, 0.11, 11, at: time, cutoff: 0.57)
            if random() < 0.60 {
                mode(810 + random() * 2450, 0.058, 5, at: time + 4, rise: 0.11)
            }
        case "touch", "drop", "skip", "eat":
            let weight: Float = name == "touch" ? 0.53 : name == "eat" ? 0.67 : name == "skip" ? 0.79 : 1
            let hz = (390 - strength * 176) * pitch / weight
            let body = weight * (0.20 + strength * 0.79)
            mode(0, 0.30 * body, 64, attack: 2.2, cutoff: 0.081)
            mode(0, 0.18 * body, 26, attack: 0.75, cutoff: 0.46)
            mode(hz * 0.59, 0.11 * body, 27, at: 1.5, attack: 1, rise: -0.055)
            mode(hz * 1.57, 0.088 * body, 13, at: 7, rise: 0.15)
            // Staggered bursts suggest the collapse of the cavity and spray.
            for _ in 0..<(3 + Int(18 * weight * strength)) {
                let delay = 3 + 143 * powf(random(), 1.8)
                let frequency = hz * (1.3 + random() * 4.1)
                mode(
                    frequency, body * (0.035 + random() * 0.061), 3 + random() * 6,
                    at: delay, rise: 0.03 + random() * 0.16)
            }
            if strength > 0.35 {
                mode(0, 0.13 * body, 62, at: 38, attack: 27, cutoff: 0.38)
                mode(hz * 4.91, 0.065 * body, 6, at: 150 + 95 * random(), rise: 0.12)
            }
        case "lift":
            mode(0, 0.25, 63, attack: 12, cutoff: 0.072)
            mode(0, 0.083, 43, attack: 16, cutoff: 0.40)
            mode(340 * pitch, 0.057, 19, at: 25, attack: 5, rise: 0.23)
            mode(690 * pitch, 0.043, 13, at: 92 + 62 * random(), rise: 0.24)
        case "collision":
            let hz = 476 * pitch
            mode(0, 0.22, 7, cutoff: 0.53)
            mode(hz * 0.46, 0.11, 28)
            mode(hz, 0.12, 35)
            mode(hz * 2.63, 0.076, 17)
            mode(hz * 4.72, 0.054, 13)
        case "bloom", "chime":
            // Suspended ceramic tones share a D-major pentatonic scale.
            let hz = scaleNote() * (name == "chime" ? 2 : 1)
            mode(hz, 0.059, 470, attack: 12)
            mode(hz + 1.87, 0.021, 375, attack: 17)
            mode(hz * 2.03, 0.049, 185, attack: 1.5)
            mode(hz * 3.81, 0.021, 126, attack: 1.3)
            if name == "bloom" {
                mode(hz * 1.5, 0.049, 550, at: 125, attack: 65)
                mode(hz * 2, 0.036, 482, at: 297, attack: 48)
                mode(0, 0.072, 243, attack: 75, cutoff: 0.35)
            }
        default: break
        }
    }
}
