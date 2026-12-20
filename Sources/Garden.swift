import Foundation
import simd

private struct Mote {
    var p, v: V
    var age, life, r: Float
    var gold: Bool
}
private func unit(_ a: Float) -> V { V(cos(a), sin(a)) }

// Watch actual strokes in world space. Close a loop to pull a garland of
// plankton into the current. Lanterns answer in order around the circle.
final class Garden {
    private var rng = RNG(state: 5671)
    private var sparks = [Mote]()
    private var stroke = [V]()
    private var crowns = [Q]()
    private var cooldown = 0
    private var replies = [(p: V, due: Int)]()
    private(set) var answers = 0
    var aim: (V, V)?
    private var last = V.zero
    private(set) var blooms = 0
    private(set) var lastBloom: (V, Float)?
    private func emit(_ p: V, _ v: V, _ life: Float, _ r: Float, _ gold: Bool) {
        sparks.append(Mote(p: p, v: v, age: 0, life: life, r: r, gold: gold))
        if sparks.count > 650 { sparks.removeFirst(100) }
    }
    func event(_ name: String, _ p: V, _ energy: Float) {
        switch name {
        case "rain":
            if crowns.count < 64 { crowns.append(Q(p.x, p.y, 0, energy)) }
        case "drop", "skip", "eat", "touch", "lift", "bloom":
            for _ in 0..<Int(9 + energy * 27) {
                let v = unit(rng.unit() * 6.283) * (rng.unit() * 0.5 + 0.13)
                emit(
                    p, v * energy, 0.21 + rng.unit() * 0.74, 0.004 + 0.016 * rng.unit(),
                    name == "skip" || name == "bloom")
            }
        default: break
        }
    }
    func step(_ pond: Pond, _ school: School, _ height: Float) {
        if pond.dusk > 0.18 && pond.tick % 4 == 0 {
            for fish in school.fish {
                let joint = fish.spine()[24]
                let p = V(joint.x, joint.y)
                let v = unit(rng.unit() * 6.28)
                emit(
                    p + v * 0.008, v * 0.064, 0.7 + rng.unit() * 0.7, 0.005 + rng.unit() * 0.009,
                    fish.pattern == 2)
            }
        }
        for i in crowns.indices { crowns[i].z += 1 / 120 }
        crowns.removeAll { $0.z > 0.26 }
        while let note = replies.first, note.due <= pond.tick {
            replies.removeFirst()
            // Reacquire the drifting light. Moving it away before the note
            // arrives breaks the chain at that point.
            guard let lamp = pond.bodies.first(where: { $0.kind == 5 && distance($0.p, note.p) < 0.08 })
            else { continue }
            answers += 1
            pond.impulse(lamp.p, 0.72)
            pond.onSound?("chime", lamp.p, 0.68)
            for j in 0..<36 {
                let ray = unit(Float(j) * 2.39996)
                emit(
                    lamp.p + ray * 0.042, ray * (0.2 + 0.24 * rng.unit()), 0.6 + rng.unit(),
                    0.014 + 0.018 * rng.unit(), true)
            }
        }
        cooldown -= 1
        trace(pond, height)
        for i in sparks.indices {
            var m = sparks[i]
            m.age += 1 / 120
            m.v += (pond.current(m.p) - m.v) * 0.022
            m.p += m.v / 120
            sparks[i] = m
        }
        sparks.removeAll { $0.age > $0.life }
    }
    func trace(_ pond: Pond, _ height: Float) {
        if pond.down && pond.held == nil {
            let p = pond.pointer
            if stroke.isEmpty || distance(p, last) > 0.004 * height {
                stroke.append(p)
                if stroke.count > 270 { stroke.removeFirst() }
                last = p
                for _ in 0..<3 {
                    emit(
                        p, unit(rng.unit() * 6.28) * 0.13, 0.5 + 0.78 * rng.unit(),
                        0.008 + 0.014 * rng.unit(), false)
                }
                if cooldown <= 0, stroke.count >= 14 {
                    // A deliberate return near an earlier point with sufficient enclosed area.
                    for i in 0..<(stroke.count - 12) where distance(p, stroke[i]) < 0.045 * height {
                        let path = stroke[i...]
                        var area: Float = 0
                        var lengthSum: Float = 0
                        var centroid = V.zero
                        var prev = p
                        for q in path {
                            area += (q.x - prev.x) * (q.y + prev.y) * 0.5
                            lengthSum += distance(q, prev)
                            centroid += q
                            prev = q
                        }
                        if abs(area) > 0.007 * height * height
                            && abs(area) * 12.566 > lengthSum * lengthSum * 0.53
                        {
                            let center = centroid / Float(path.count)
                            let radius = sqrt(abs(area) / Float.pi)
                            blooms += 1
                            lastBloom = (center, radius)
                            for j in 0..<160 {
                                let direction = unit(Float(j) * 2.39996)
                                let offset = direction * radius * sqrt(rng.unit())
                                let tangent = V(offset.y, -offset.x) * (area > 0 ? 1 : -1)
                                emit(
                                    center + offset, tangent * 2.3 + offset * 0.68, 1.2 + 2.5 * rng.unit(),
                                    0.012 + 0.018 * rng.unit(), j % 3 == 0)
                            }
                            if pond.dusk > 0.5 {
                                let lamps = pond.bodies.filter { $0.kind == 5 }
                                let order = lamps.sorted {
                                    let a = $0.p - center
                                    let b = $1.p - center
                                    return atan2(a.y, a.x) * area < atan2(b.y, b.x) * area
                                }
                                replies = order.enumerated().map { (i, b) in (b.p, pond.tick + 36 + i * 32) }
                            }
                            pond.shed(center)
                            pond.onSound?("chime", p, 0.7)
                            cooldown = 180
                            stroke.removeAll(keepingCapacity: true)
                            break
                        }
                    }
                }
            }
        } else {
            stroke.removeAll(keepingCapacity: true)
        }
    }
    func instances(_ pond: Pond, _ school: School) -> [Q] {
        var list = [Q]()
        let t = pond.t
        let dusk = pond.dusk
        if let (p, q) = aim {
            let d = q - p
            for j in 0...12 {
                let a = Float(j) / 12
                let pos = p + d * a
                list.append(Q(pos.x, pos.y, 0.008 + 0.004 * a, 0))
                list.append(Q(1, 0.91, 0.67, 0.43 + 0.16 * sin(t * 9 - a * 9)))
            }
        }
        for hit in crowns {
            let age = hit.z / 0.26
            list.append(Q(hit.x, hit.y, 0.005 + 0.055 * age, 2))
            list.append(Q(0.65, 0.88, 0.96, hit.w * (1 - age)))
        }
        for p in school.food {
            list.append(Q(p.x, p.y, 0.0054, 1))
            list.append(Q(1, 0.7, 0.23, 1))
        }
        for m in sparks {
            let alpha = (1 - m.age / m.life) * (0.62 + 0.25 * cos(m.age * 29))
            list.append(Q(m.p.x, m.p.y, m.r, 0))
            list.append(m.gold ? Q(1, 0.55, 0.145, alpha) : Q(0.16, 0.94, 1, alpha * (0.6 + dusk)))
        }
        for j in 0..<96 {
            let a = Float(j) * 12.387 + sin(Float(j) * 11.29) * 5
            let p = V(
                0.76 * sin(a) + 0.065 * cos(t * 0.41 + a), 0.43 * cos(a * 7) + 0.057 * sin(t * 0.58 + a * 9))
            let flash = pow(0.5 + 0.5 * sin(a * 4 + t * (1.58 + sin(a * 7))), 4)
            list.append(Q(p.x, p.y, 0.006 + dusk * (0.019 + sin(a) * 0.008), 0))
            list.append(Q(1, 0.81, 0.37, flash * (0.27 + dusk * 0.96)))
        }
        return list
    }
}
