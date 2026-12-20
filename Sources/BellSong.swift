import Foundation
import simd

/// Bells stay in left-to-right pitch order. The visual pulse is timed on
/// the same tick as the strike so the game remains playable while muted.
final class BellSong {
    private(set) var bells = [Toy]()
    private(set) var sequence = [Int]()
    private(set) var cursor = 0, misses = 0
    private var delay = 0, next = 0
    var listening: Bool { delay > 0 }
    var count: Int { sequence.count }
    var complete: Bool { cursor == 5 }
    init() {
        for i in 0..<4 {
            let p = V((Float(i) - 1.5) * 0.308, i == 1 || i == 2 ? -0.075 : 0.088)
            bells.append(Toy(id: -1 - i, kind: 3, p: p, r: 0.109))
        }
    }
    func start(_ seed: UInt64) {
        sequence.removeAll()
        var random = RNG(state: seed)
        for _ in 0..<3 { append(&random) }
        misses = 0
        listen()
    }
    private func append(_ random: inout RNG) {
        let k = min(2, Int(random.unit() * 3))
        let prior = sequence.last ?? 4
        sequence.append(sequence.isEmpty ? min(3, Int(random.unit() * 4)) : k + (k >= prior ? 1 : 0))
    }
    func listen() {
        cursor = 0
        next = 0
        delay = 81
    }
    func step(_ pond: Pond, _ flash: inout [Int: Float]) {
        for i in bells.indices {
            let phase = pond.t * 2.1 + Float(i) * 1.33
            let jolt = flash[bells[i].id] ?? 0
            bells[i].roll = 0.04 * sin(phase) + 0.36 * jolt * sin(12 * jolt)
            bells[i].z = 0.004 * cos(phase) + 0.04 * jolt
        }
        guard delay > 0 else { return }
        delay -= 1
        if delay == 0 && next < count {
            ring(sequence[next], pond, &flash)
            next += 1
            delay = 59
        }
    }
    private func ring(_ i: Int, _ pond: Pond, _ flash: inout [Int: Float]) {
        let t = bells[i]
        flash[t.id] = 1
        pond.impulse(t.p, 0.93)
        pond.onSound?("note\(i)", t.p, 0.93)
    }
    enum Result { case busy, note, missed, verse, victory }
    func tap(_ i: Int, _ pond: Pond, _ flash: inout [Int: Float], _ rng: inout RNG) -> Result {
        guard !listening, bells.indices.contains(i), !sequence.isEmpty else { return .busy }
        ring(i, pond, &flash)
        if complete { return .note }
        guard i == sequence[cursor] else {
            misses += 1
            listen()
            return .missed
        }
        cursor += 1
        if cursor == 5 { return .victory }
        if cursor == count {
            append(&rng)
            listen()
            return .verse
        }
        return .note
    }
}
