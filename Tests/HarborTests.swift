import Foundation
import simd

// Standalone tests, no renderer or sound device needed.
// swiftc -O -whole-module-optimization Sources/{Pond,Harbor}.swift Tests/HarborTests.swift -o .context/tmp/harbor-tests
private final class Trial {
    let p = Pond()
    let h = Harbor()
    var events = [String]()
    var impact = [Toy]()
    init() {
        p.onSound = { [weak self] name, pos, intensity in
            precondition(length(pos).isFinite && (0...1).contains(intensity))
            self?.events.append(name)
        }
        h.onLand = { [weak self] toy in self?.impact.append(toy) }
    }
    func step(_ n: Int = 1) {
        for _ in 0..<n {
            p.step()
            h.step(p)
        }
    }
}

private func testNavigation() {
    let tr = Trial()
    let h = tr.h
    precondition(h.toys.map(\.kind) == [0, 1, 2, 3])
    for p in [V.zero, V(-0.22, 0.11), V(0.14, 0)] {
        precondition(h.pick(p) == nil, "toy blocks a water or leaf gesture")
    }
    let stars: [V] = [
        V(0.55, 0.29), V(-0.55, -0.29), V(-0.55, 0.29), V(0.55, -0.29),
        V(-0.55, 0), V(0.55, 0), V(-0.55, 0), .zero, V(0, -0.29), V(0, 0.29), V(0, -0.29),
    ]
    var worst: Float = 0
    var slowest = 0
    for q in stars {
        h.steer(to: q)
        var elapsed = 0
        while elapsed < 600 && h.destination != nil {
            tr.step()
            elapsed += 1
        }
        worst = max(worst, distance(h.boat.p, q))
        slowest = max(slowest, elapsed)
        precondition(distance(h.boat.p, q) < 0.09 && h.destination == nil, "missed star \(q)")
    }
    print(
        "autopilot \(stars.count) waypoints including reversals, worst endpoint \(worst), longest \(slowest) ticks"
    )
}

private func testMotor() {
    let tr = Trial()
    let normal = Trial()
    let h = tr.h
    h.steer(to: V(-0.48, -0.15))
    h.drive = V(0, 1)
    normal.h.drive = h.drive
    h.boost = true
    tr.step(66)
    normal.step(66)
    precondition(h.destination == nil && h.boosting && h.fuel < 0.7)
    precondition(length(h.boat.v) > 1.25 * length(normal.h.boat.v))
    let boosted = length(h.boat.v)
    tr.step(100)
    precondition(!h.boosting && h.fuel == 0, "boost should lock out")
    h.boost = false
    h.drive = V(1, -1)
    let initial = h.boat.yaw
    tr.step(74)
    precondition(h.boat.yaw - initial > 1.15 && dot(h.boat.v, h.boat.forward) < 0)
    h.drive = .zero
    tr.step(380)
    precondition(h.fuel == 1 && tr.events.contains("waterjet"))
    print(
        "motor normal \(length(normal.h.boat.v)), boosted \(boosted), reverse, lockout and recharge")
}

private func testGrip() {
    for id in 0...3 {
        let tr = Trial()
        let h = tr.h
        let toy = h.toys[id]
        let point = toy.p + toy.forward * toy.r * 0.72
        precondition(h.pick(point) == id, "grip failed for \(id)")
        h.press(id, point)
        tr.step()
        precondition(distance(toy.p, h.toys[id].p) < 1e-4 && h.toys[id].z > 0)
        h.drag(point + V(0.13, 0.06))
        tr.step(48)
        precondition(distance(toy.p, h.toys[id].p) > 0.08)
        h.release(tr.p, tap: false)
        precondition(h.toys[id].airborne && length(h.toys[id].v) < 0.04)
        tr.step(144)
        precondition(tr.impact.count == 1 && tr.impact[0].id == id && tr.events.contains("lift"))
        h.press(id, h.toys[id].p)
        tr.step(10)
        h.cancel()
        precondition(h.held == nil && !h.toys[id].held && h.toys[id].v == .zero)
    }
    print("four offset grips, airborne releases, cancellation and one-shot splash events")
}

private func testThrow() {
    var speeds = [Float]()
    for hz in [30, 60, 120] {
        let tr = Trial()
        let h = tr.h
        tr.p.bodies = []
        h.toys = [h.boat, h.toys[2]]
        let ball = h.toys[1]
        h.press(ball.id, ball.p)
        for j in 1...hz / 2 {
            h.drag(ball.p + V(-Float(j) / Float(hz) * 0.87, 0))
            tr.step(120 / hz)
        }
        let landing = h.landing!
        let time = h.landingTime
        h.release(tr.p, tap: false)
        speeds.append(length(h.toys[1].v))
        for _ in 0..<120 where tr.impact.isEmpty { tr.step() }
        precondition(abs(time - 55 / 120) < 0.0001)
        precondition(distance(landing, tr.impact[0].p) < 1e-5)
        tr.step(150)
        precondition(tr.events.filter { $0 == "bounce" }.count == 3 && tr.impact.count == 1)
    }
    precondition(speeds.max()! - speeds.min()! < 0.01)
    print("ball 30/60/120 Hz release speeds \(speeds), splash prediction checked")
}

private func testTap() {
    for (i, sound) in ["horn", "quack", "bounce", "bell"].enumerated() {
        let tr = Trial()
        let h = tr.h
        h.press(i, h.toys[i].p)
        h.release(tr.p, tap: true)
        tr.step(60)
        precondition(tr.events.contains(sound))
        if i == 3 { precondition(tr.events.filter { $0 == "bell" }.count == 3) }
    }
    let tr = Trial()
    let h = tr.h
    h.toys[1].p = V(0.39, 0.23)
    let start = distance(h.toys[1].p, h.boat.p)
    h.horn(tr.p)
    tr.step(540)
    let end = distance(h.toys[1].p, h.boat.p)
    precondition(end < start * 0.5 && tr.events.contains("quack"), "horn did not summon duck")
    print("tap responses, three buoy notes, duck distance \(start) -> \(end)")
}

private func testCoupling() {
    let tr = Trial()
    let h = tr.h
    tr.p.bodies = [Body(p: V(-0.145, 0.066), r: 0.036, angle: 0, kind: 1)]
    h.toys = [h.boat, h.toys[2]]
    h.toys[1].p = V(0.094, 0.075)
    h.drive = V(0, 1)
    tr.step(64)
    precondition(tr.p.bodies[0].p.x > -0.058, "tug did not move maple")
    precondition(tr.p.field.contains { abs($0) > 0.05 }, "no wake")
    tr.step(66)
    precondition(h.toys[1].p.x > 0.22, "tug did not move ball")
    let stirred = Trial()
    let still = Trial()
    let start = V(0.14, 0)
    stirred.h.toys[2].p = start
    still.h.toys[2].p = start
    stirred.p.press(V(0.15, -0.14))
    for i in 1...42 {
        stirred.p.drag(V(0.15, -0.14 + Float(i) / 150))
        stirred.step()
        still.step()
    }
    stirred.p.release()
    stirred.step(64)
    still.step(64)
    let extra = stirred.h.toys[2].p.y - still.h.toys[2].p.y
    precondition(extra > 0.026, "stirring failed to carry ball")
    print("boat, leaf and ball interaction, drift above still-water control \(extra)")
}

private func endurance() {
    let tr = Trial()
    let h = tr.h
    tr.p.rainTarget = 1
    var rng = RNG(state: 90321)
    h.press(1, h.toys[1].p)
    for _ in 0..<16 { h.spawn(2, .zero, tr.p) }
    precondition(h.toys.count == 12 && h.held == 1 && h.toys.contains { $0.id == 1 })
    h.cancel()
    var peak: Float = 0
    for i in 0..<3600 {
        let p = V(1.9 * rng.unit() - 0.95, 1.2 * rng.unit() - 0.6)
        if i % 71 == 0 { h.spawn(1 + (i / 71) % 3, p, tr.p) }
        if i % 146 == 0 { h.horn(tr.p) }
        if i % 120 == 0 {
            h.press(h.toys[(i / 120) % h.toys.count].id, h.toys[(i / 120) % h.toys.count].p)
        }
        if i % 120 < 36 { h.drag(p) }
        if i % 120 == 36 { h.release(tr.p, tap: false) }
        h.drive = V(sin(Float(i) * 0.033), 0.96)
        h.boost = i % 570 < 166
        tr.step()
        for t in h.toys {
            precondition(abs(t.p.x) <= 0.72 && abs(t.p.y) <= 0.39)
            precondition(
                abs(t.z) < 0.5 && length(t.v) < 3.41 && t.yaw.isFinite && t.roll.isFinite
                    && t.pitch.isFinite)
        }
        precondition(h.toys.count == 12 && h.boat.id == 0 && (0...1).contains(h.fuel))
        if i % 12 == 0 {
            precondition(tr.p.field.allSatisfy { $0.isFinite && abs($0) < 6 })
            peak = max(peak, tr.p.field.max()!, abs(tr.p.field.min()!))
        }
    }
    print("12 toys at 120 Hz for 30 simulated seconds, sampled wave peak \(peak)")
}

@main struct HarborTests {
    static func main() {
        testNavigation()
        testMotor()
        testGrip()
        testThrow()
        testTap()
        testCoupling()
        endurance()
        print("Harbor tests passed")
    }
}
