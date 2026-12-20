import Foundation

// Compile standalone with Sources/Audio.swift.
typealias V = SIMD2<Float>

private func frames(_ audio: PondAudio, _ count: Int) -> [Float] {
    var samples = [Float]()
    samples.reserveCapacity(count * 1600)
    for _ in 0..<count {
        let data = audio.offlineFrame()
        precondition(data.count == 6400)
        data.withUnsafeBytes { samples.append(contentsOf: $0.bindMemory(to: Float.self)) }
    }
    precondition(samples.allSatisfy { $0.isFinite && abs($0) < 0.85 })
    return samples
}

private func energy(_ x: [Float]) -> V {
    var result = V.zero
    for i in stride(from: 0, to: x.count, by: 2) {
        let pair = V(x[i], x[i + 1])
        result += pair * pair
    }
    return result
}

// Correlate the isolated stereo response with one pitch, summing both
// channels so a panning change alone cannot satisfy the pitch test.
private func tone(_ x: [Float], _ hz: Double) -> Double {
    var re = 0.0
    var im = 0.0
    for i in stride(from: 0, to: x.count, by: 2) {
        let phase = Double(i / 2) * 2 * .pi * hz / 48_000
        let value = Double(x[i] + x[i + 1])
        re += value * cos(phase)
        im += value * sin(phase)
    }
    return re * re + im * im
}

@main struct SoundTests {
    static func main() throws {
        let control = PondAudio()
        _ = frames(control, 12)
        let baseline = frames(control, 24)
        func response(_ name: String, _ x: Float, _ amplitude: Float) -> [Float] {
            let synth = PondAudio()
            _ = frames(synth, 12)
            synth.sound(name, V(x, 0), amplitude)
            return zip(frames(synth, 24), baseline).map(-)
        }
        let toys = ["horn", "quack", "bell", "bounce", "waterjet", "star", "victory"]
        let events =
            ["touch", "lift", "drop", "glide", "rain", "skip", "eat", "collision", "bloom", "chime"] + toys
        var fingerprints = Set<Float>()
        for event in events {
            let left = response(event, -0.76, 0.8)
            let right = response(event, 0.76, 0.8)
            let l = energy(left)
            let r = energy(right)
            precondition(l.x > 1.5 * l.y && r.y > 1.5 * r.x)
            let onset = left.firstIndex { abs($0) > 0.0001 }!
            precondition(onset / 2 < 800)
            fingerprints.insert(l.x)
            print(event, "delay samples", onset / 2, "L/R energy at left", l.x / l.y)
        }
        precondition(fingerprints.count == events.count)
        precondition(response("drop", -0.76, 0.8) == response("drop", -0.76, 0.8))
        precondition(energy(response("touch", 0, 0)) == .zero)
        precondition(energy(response("drop", 0, 1)).x > energy(response("drop", 0, 0.2)).x * 3)
        for (i, hz) in [293.665, 369.994, 440, 587.33].enumerated() {
            let sample = response("note\(i)", 0.18, 0.93)
            precondition(tone(sample, hz) > 8 * tone(sample, hz * 1.06))
        }
        let low = response("bell", -0.76, 0.9)
        let high = response("bell", 0.76, 0.9)
        precondition(tone(low, 293.665) > tone(low, 659.255) * 8)
        precondition(tone(high, 659.255) > tone(high, 293.665) * 8)
        let shortCall = response("quack", 0, 0.8)
        let doubleCall = response("quack", 0, 1)
        let afterFirstCall = 12 * 1600
        precondition(
            energy(Array(doubleCall.dropFirst(afterFirstCall))).x
                > energy(Array(shortCall.dropFirst(afterFirstCall))).x * 5)
        for event in toys {
            let isolated = response(event, 0, 1)
            let rms = sqrt(energy(isolated).x / Float(isolated.count / 2))
            let peak = isolated.map(abs).max()!
            print(event, "isolated RMS and peak", rms, peak)
            precondition(rms > 0.004 && rms < 0.08 && peak < 0.4)
        }
        func spray(_ every: Int) -> [Float] {
            let jet = PondAudio()
            var mix = [Float]()
            for i in 0..<60 {
                if i % every == 0 { jet.sound("waterjet", V.zero, 0.8) }
                mix += frames(jet, 1)
            }
            return mix
        }
        precondition(spray(1) == spray(5), "One spray packet per 5 frames at 60 Hz")
        precondition(spray(1) != spray(60), "The jet must keep producing new water")
        let room = PondAudio()
        room.setWeather(1, 1)
        _ = frames(room, 120)
        let rain = frames(room, 24)
        precondition(energy(rain).x > energy(baseline).x * 2)
        room.muted = true
        _ = frames(room, 2)
        room.sound("bloom", V.zero, 1)
        precondition(energy(frames(room, 24)) == .zero)
        room.muted = false
        precondition(energy(frames(room, 24)).x > 0)
        let t = ProcessInfo.processInfo.systemUptime
        var peak: Float = 0
        for frame in 0..<240 {
            for _ in 0..<(frame == 0 ? 1000 : 3) {
                room.sound(events[frame % events.count], V.zero, 1)
            }
            peak = max(peak, frames(room, 1).map(abs).max()!)
        }
        print("Stress peak", peak, "240 frames and checks, seconds", ProcessInfo.processInfo.systemUptime - t)
        if CommandLine.arguments.contains("--live") {
            let live = PondAudio()
            live.muted = true
            live.start()
            for _ in 0..<40 where !live.isRunning { Thread.sleep(forTimeInterval: 0.05) }
            precondition(live.isRunning)
            print("Native graph rendered while muted")
        }
        if let path = ProcessInfo.processInfo.environment["AUDITION"] {
            let audio = PondAudio()
            var data = Data()
            let end = 60 * events.count
            for frame in 0..<(end + 300) {
                if frame % 60 == 18, frame / 60 < events.count {
                    let x: Float = (frame / 60) % 2 == 0 ? -0.34 : 0.34
                    audio.sound(events[frame / 60], V(x, 0), 0.9)
                }
                if frame == end + 40 { audio.setWeather(0.75, 1) }
                if frame > end + 60 && frame < end + 240 {
                    let p = V(sin(Float(frame) * 0.04), 0)
                    audio.sound("waterjet", p, 0.9)
                    if frame % 7 == 0 { audio.sound("rain", p, 0.47) }
                    if frame % 50 == 0 { audio.sound("star", p, 0.8) }
                    if frame == end + 87 { audio.sound("quack", p, 1) }
                    if frame == end + 137 { audio.sound("horn", p, 1) }
                }
                data.append(audio.offlineFrame())
            }
            try data.write(to: URL(fileURLWithPath: path))
        }
        print("Audio checks passed")
    }
}
