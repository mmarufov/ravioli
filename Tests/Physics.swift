import Foundation
import simd

// Compile with Tests/physics.sh. Test fixed simulation ticks without Metal.
private func check(_ ok: @autoclosure () -> Bool, _ reason: String, line: Int = #line) {
    if !ok() { fatalError("Physics.swift:\(line): \(reason)") }
}

extension Pond {
    fileprivate func advance(_ n: Int) { for _ in 0..<n { step() } }
    fileprivate var peak: Float { max(abs(field.min()!), abs(field.max()!)) }
    fileprivate var volume: Double {
        var sum: Double = 0
        for y in 1..<(H - 1) {
            for x in 1..<(W - 1) { sum += Double(field[y * W + x]) }
        }
        return sum
    }
}

private func waves() {
    for q in [V.zero, V(-0.878, 0), V(0.9, -0.5)] {
        let p = Pond()
        p.bodies = []
        p.impulse(q, 1)
        check(abs(p.volume) < 1e-4, "a tap must conserve height, even at the bank")
        p.advance(2)
        let peak = p.peak
        check(peak > 0.5 && peak < 6, "impact must be visible and unclipped")
        p.advance(36)
        if q.x < -0.8 {
            for y in 1..<(H - 1) {
                check(p.field[y * W + W - 2] == 0, "water wrapped to opposite bank")
            }
        }
        p.advance(562)
        check(p.peak < 0.02, "a single disturbance must settle within five seconds")
        check(abs(p.volume) < 0.02, "water drifted after settling")
        print("tap \(q)  peak \(peak)  after 5s \(p.peak)  summed height \(p.volume)")
    }
}

private func manipulation() {
    let pond = Pond()
    let pad = pond.bodies[0]
    let target = pad.p - pad.axis * pad.r * 0.8
    check(pond.pick(pad.p + pad.axis * pad.r * 0.81) == nil, "empty notch caught the pointer")
    pond.press(target)
    check(pond.held == 0, "edge grab missed")
    pond.step()
    check(distance(pond.bodies[0].p, pad.p) < 0.0001, "grab snapped the center to cursor")
    check(pond.bodies[0].lift > 0 && pond.bodies[0].lift < 1, "instant lift")
    pond.drag(.zero)
    pond.step()
    pond.cancel()
    check(pond.held == nil && !pond.down && pond.bodies[0].v == .zero, "stuck drag after focus loss")

    func flick(pause: Int, kind: Int = 1, hz: Int = 60) -> (Float, Float, Int) {
        let p = Pond()
        p.bodies = [Body(p: V(-0.3, 0), r: 0.04, angle: 0, kind: kind)]
        p.press(V(-0.3, 0))
        for frame in 1...(hz * 3 / 5) {
            p.drag(V(-0.3 + 0.6 * Float(frame) / Float(hz), 0))
            p.advance(120 / hz)
        }
        p.advance(pause)
        let x = p.bodies[0].p.x
        p.release()
        let speed = p.bodies[0].v.x
        var entry: Int = 0
        while entry < 120 && p.bodies[0].lift > 0 {
            p.step()
            entry += 1
        }
        return (speed, p.bodies[0].p.x - x, entry)
    }
    let throwTrial = flick(pause: 0)
    let stopped = flick(pause: 24)
    check(throwTrial.0 > 0.4 && throwTrial.1 > 0.09, "throw lost velocity on second substep")
    check(stopped.0 < 0.004 && abs(stopped.1) < 0.001, "stale release velocity")
    check((20...45).contains(throwTrial.2), "missing airborne interval")
    check(flick(pause: 0, kind: 2).2 > throwTrial.2, "petals should flutter down more slowly")
    let speeds = [30, 60, 120].map { flick(pause: 0, hz: $0).0 }
    check(speeds.max()! / speeds.min()! < 1.05, "release depended on drag callback cadence")
    print("30 / 60 / 120 Hz straight drag release speeds \(speeds)")
    print("flick vs 200ms hold  speeds \(throwTrial.0) / \(stopped.0)  flight \(throwTrial.2) ticks")
}

private func currents() {
    let p = Pond()
    let same = Pond()
    p.bodies = []
    same.bodies = []
    p.press(.zero)
    same.press(.zero)
    for _ in 0..<500 { p.drag(.zero) }
    p.release()
    same.release()
    check(p.field == same.field, "stationary events pumped water")
    func spin(_ direction: Float) -> Pond {
        let pond = Pond()
        pond.bodies = []
        pond.press(V(0.18, 0))
        for i in 1...120 {
            let a = direction * 2 * .pi * Float(i) / 120
            pond.drag(V(0.18 * cos(a), 0.18 * sin(a)))
            pond.step()
        }
        pond.release()
        return pond
    }
    let cw = spin(1)
    let ccw = spin(-1)
    let q = V(0.18, 0)
    let forward = cw.current(q).y
    let backward = ccw.current(q).y
    check(forward > 0.08 && backward < -0.08, "swirl did not reverse the current")
    cw.bodies = [Body(p: q, r: 0.015, angle: 0, kind: 2)]
    cw.advance(40)
    check(cw.bodies[0].p.y > 0.012, "water cannot carry a resting petal")
    print("swirl at \(q)  y velocities \(forward) / \(backward)  petal travel \(cw.bodies[0].p.y)")
    cw.advance(1200)
    check(length(cw.current(q)) < 0.018, "circulation persisted indefinitely")

    let wake = Pond()
    wake.bodies = [Body(p: .zero, v: V(0.4, 0), r: 0.05, angle: 0, kind: 0)]
    wake.advance(6)
    check(wake.peak > 0.01, "moving pad left no wake")
}
private func contact() {
    let p = Pond()
    p.bodies = [
        Body(p: V(-0.046, 0), v: V(0.25, 0), r: 0.05, angle: 0, kind: 1),
        Body(p: V(0.032, 0), r: 0.05, angle: 0, kind: 1),
    ]
    var sounds = 0
    p.onSound = { name, _, _ in if name == "collision" { sounds += 1 } }
    p.advance(8)
    check(p.bodies[1].v.x > 0.08, "contact failed to transfer momentum")
    p.advance(120)
    check(sounds == 1, "duplicated or missed contact event")
    p.bodies = [Body(p: V(0.859, 0), v: V(0.6, 0), r: 0.04, angle: 0, kind: 0)]
    p.advance(2)
    check(p.bodies[0].v.x < 0, "outward velocity pinned to bank")
    let raft = Pond()
    raft.bodies = [
        Body(p: V(-0.018, 0), r: 0.015, angle: 0, kind: 2),
        Body(p: V(0.018, 0), r: 0.015, angle: 0, kind: 2),
    ]
    raft.advance(150)
    let gap = distance(raft.bodies[0].p, raft.bodies[1].p)
    check(gap > 0.022 && gap < 0.026, "petal pair failed to raft")
    print("one contact sound  petal spacing 0.036 -> \(gap)")
}

private func skipping() {
    let p = Pond()
    var skips = [Float]()
    var landed = 0
    p.onSound = { name, _, e in
        if name == "skip" { skips.append(e) }
        if name == "drop" { landed += 1 }
    }
    p.toss(V(-0.65, 0), V(1.3, 0))
    p.advance(180)
    check(skips.count >= 3 && landed == 1, "stone failed to bounce and sink")
    check(zip(skips, skips.dropFirst()).allSatisfy { $0 > $1 }, "impact energy increased")
    check(!p.bodies.contains { $0.kind == 4 }, "spent stone remained in pool")
    print("stone impact strengths \(skips) then sink")
}
private func lanterns() {
    let p = Pond()
    var chimes = 0
    p.onSound = { name, _, _ in if name == "chime" { chimes += 1 } }
    p.lantern(.zero)
    check(chimes == 0, "lantern sounded before water entry")
    p.advance(40)
    let lamp = p.bodies.last!
    check(lamp.kind == 5 && lamp.lift == 0 && chimes == 1, "missing lantern entry")
    let corner = lamp.p + (lamp.axis + V(-lamp.axis.y, lamp.axis.x)) * (0.96 * lamp.r)
    check(p.pick(lamp.p + lamp.axis * (1.03 * lamp.r)) == nil, "outside square caught pointer")
    p.press(corner)
    check(p.held == p.bodies.count - 1, "rotated corner missed")
    p.advance(2)
    check(distance(lamp.p, p.bodies.last!.p) < 0.0001, "corner grab snapped")
    for _ in 0..<10 { p.lantern(V(0.25, 0)) }
    check(p.bodies.filter { $0.kind == 5 }.count == 6, "lantern budget exceeded")
    check(p.bodies[p.held!].p.x < 0.02, "held lamp was recycled")
    p.drag(V(-0.1, 0.04))
    p.advance(12)
    p.release()
    p.advance(100)
    check(chimes == 7, "expected one chime per landing, including re-release")
    let q = Pond()
    q.bodies = [
        Body(p: .zero, r: 0.046, angle: 0, kind: 5),
        Body(p: V(0.082, 0), r: 0.046, angle: 0, kind: 5),
    ]
    q.advance(1)
    check(q.bodies[1].p.x - q.bodies[0].p.x >= 0.0919, "lanterns interpenetrated")
    print("lantern corner grab, square contact, six-lamp cap, \(chimes) impact chimes")
}
private func stress() {
    let p = Pond()
    var events = Set<String>()
    p.onSound = { name, _, intensity in
        check((0...1).contains(intensity), "invalid event intensity")
        events.insert(name)
    }
    p.rainTarget = 1
    p.duskTarget = 1
    p.shed(.zero)
    let spare = p.bodies.last!
    p.press(spare.p)
    for _ in 0..<24 { p.shed(V(0.2, 0.3)) }
    check(p.bodies[p.held!].r == spare.r, "eviction invalidated the held object")
    p.release()
    p.step()
    check(p.rain > 0 && p.rain < 0.05 && p.dusk > 0 && p.dusk < 0.05, "instant weather")
    var peak: Float = 0
    for i in 0..<3600 {
        if i % 49 == 0 { p.toss(V(0, 0.08), V(1.8, 1.2)) }
        if i % 97 == 0 { p.shed(V(0, 0.08)) }
        let q = V(sin(Float(i) * 0.025) * 0.78, cos(Float(i) * 0.042) * 0.45)
        if i % 120 == 0 { p.press(q) }
        if i % 120 == 110 { p.release() }
        p.drag(q)
        p.step()
        check(p.bodies.count <= 44, "body budget exceeded")
        for b in p.bodies {
            check(abs(b.p.x) + b.r < 0.9002 && abs(b.p.y) + b.r < 0.5002, "body escaped")
            check(length(b.v).isFinite && b.spin.isFinite && (0...1).contains(b.lift), "invalid body state")
        }
        check(p.field.allSatisfy { $0.isFinite && abs($0) < 6 }, "nonfinite or clipped water")
        peak = max(peak, p.peak)
    }
    check(p.rain > 0.98 && p.dusk > 0.98, "weather failed to converge")
    let expected: Set = ["touch", "glide", "rain", "skip", "lift", "drop", "bloom", "collision"]
    check(expected.isSubset(of: events), "missing sound events \(expected.subtracting(events))")
    p.rainTarget = 0
    p.duskTarget = 0
    p.advance(600)
    check(p.rain < 0.002 && p.dusk < 0.002, "weather failed to clear")
    print("30s stress  \(p.bodies.count) remaining  peak \(peak)  events \(events.sorted())")
}

@main struct Physics {
    static func main() {
        waves()
        manipulation()
        currents()
        contact()
        skipping()
        lanterns()
        stress()
        print("Physics passed")
    }
}
