import Foundation
import simd

// Horizontal units are pond heights. Screen Y grows downward, Z grows up.
// Yaw turns right. Positive pitch lifts the bow, positive roll lifts starboard.
private let stepTime: Float = 1 / 120
private let gravity: Float = 3.8
private func side(_ v: V) -> V { V(-v.y, v.x) }
private func clampUnit(_ x: Float) -> Float { min(1, max(0, x)) }
private func signedLimit(_ x: Float, _ limit: Float) -> Float { min(limit, max(-limit, x)) }
private func shorten(_ v: V, _ limit: Float) -> V {
    let d = length_squared(v)
    return d > limit * limit ? v * (limit / sqrt(d)) : v
}

struct Toy {
    var id: Int
    var kind: Int  // 0 tug, 1 duck, 2 ball, 3 buoy
    var p: V
    var v: V = .zero
    var r: Float
    var yaw: Float = 0
    var z: Float = 0
    var roll: Float = 0
    var pitch: Float = 0
    var spin: Float = 0
    var vertical: Float = 0
    var paddle: Float = 0
    var held = false
    var airborne = false
    var forward: V { V(cos(yaw), sin(yaw)) }

    fileprivate var rollSpeed: Float = 0
    fileprivate var pitchSpeed: Float = 0
    fileprivate var hops = 0
    fileprivate var hitDelay = 0
    fileprivate var song = 0
    fileprivate var following = 0
    fileprivate var mooring: V = .zero
    fileprivate var mass: Float {
        switch kind {
        case 0: return 14
        case 1: return 2.1
        case 2: return 1.35
        default: return 3.5
        }
    }
    // The tug is a capsule. Its half beam is 48 percent of its half length.
    fileprivate var radius: Float {
        r * (kind == 0 ? 0.48 : kind == 1 ? 0.85 : 1)
    }
    fileprivate var bounds: V {
        kind == 0 ? V(0.68, 0.36) : V(0.72, 0.39)
    }
    fileprivate func lever(to q: V) -> V {
        kind == 0 ? forward * signedLimit(dot(q - p, forward), r - radius) : .zero
    }
    fileprivate mutating func bank() {
        let limit = bounds
        for i in 0..<2 where abs(p[i]) > limit[i] {
            let sign: Float = p[i] > 0 ? 1 : -1
            p[i] = limit[i] * sign
            if v[i] * sign > 0 {
                v[i] *= kind == 2 ? -0.82 : -0.46
                spin *= 0.78
            }
        }
    }

    // The preview integrates these same steps, including bounces off banks.
    fileprivate mutating func fly() {
        p += v * stepTime
        z += (vertical - gravity * stepTime * 0.5) * stepTime
        vertical -= gravity * stepTime
        bank()
    }
}

/// Step once after each Pond.step(). Route pointer presses by stable toy ID.
/// Supply world-space positions on the object's plane, including on drag.
/// The first water contact of a throw, tap hop or spawn calls onLand once.
/// A prediction includes the banks and nearby toys. Steering or later
/// water motion may move an obstacle after the ball leaves the hand.
final class Harbor {
    var toys: [Toy] = [
        Toy(id: 0, kind: 0, p: V(-0.37, 0.065), r: 0.115, yaw: 0.04),
        Toy(id: 1, kind: 1, p: V(-0.57, 0.139), r: 0.069, yaw: 0.78),
        Toy(id: 2, kind: 2, p: V(0.373, -0.303), r: 0.061, yaw: 0.82),
        Toy(id: 3, kind: 3, p: V(0.405, 0.01), r: 0.051, yaw: -0.22, mooring: V(0.405, 0.01)),
    ]
    var boat: Toy { toys[0] }
    private(set) var held: Int?
    var drive = V.zero  // x is right rudder, y is forward thrust
    var boost = false
    private(set) var boosting = false
    private(set) var fuel: Float = 1
    private(set) var destination: V?
    var onLand: ((Toy) -> Void)?

    private var cooling = false
    private var recharge = 0
    private var jetTimer = 0
    private var nextID = 4
    private var call = 0
    private var pointer = V.zero
    private var previous = V.zero
    private var localGrip = V.zero
    private var trail = [V](repeating: .zero, count: 4)
    private var samples = 0
    private var tick = 0

    func pick(_ q: V) -> Int? {
        var best: Toy?
        for t in toys where distance(t.p + t.lever(to: q), q) <= t.radius {
            if t.z >= (best?.z ?? -.infinity) { best = t }
        }
        return best?.id
    }

    func spawn(_ kind: Int, _ p: V, _ pond: Pond) {
        guard (0...3).contains(kind) else { return }
        if kind == 0 {
            if held == 0 { cancel() }
            destination = nil
            toys[0] = Toy(id: 0, kind: 0, p: p, r: 0.115, z: 0.045, airborne: true)
            toys[0].bank()
            return
        }
        if toys.count == 12, let index = toys.firstIndex(where: { $0.id != 0 && $0.id != held }) {
            toys.remove(at: index)
        }
        let yaw = atan2(boat.p.y - p.y, boat.p.x - p.x)
        var t = Toy(
            id: nextID, kind: kind, p: p, v: pond.current(p),
            r: [0, 0.069, 0.061, 0.051][kind], yaw: yaw, z: 0.082,
            spin: 0.32, vertical: 0.12, airborne: true)
        t.bank()
        t.mooring = t.p
        toys.append(t)
        nextID += 1
    }

    func steer(to target: V?) {
        destination = target.map { simd_clamp($0, -boat.bounds, boat.bounds) }
    }

    private(set) var aimPoint: V?
    func aimBall(at p: V) {
        guard let i = toys.firstIndex(where: { $0.id == held }), toys[i].kind == 2 else { return }
        aimPoint = simd_clamp(p, -toys[i].bounds, toys[i].bounds)
    }

    func press(_ id: Int, _ p: V) {
        guard let i = toys.firstIndex(where: { $0.id == id }) else { return }
        if held != nil { cancel() }
        if id == 0 { destination = nil }
        held = id
        toys[i].held = true
        toys[i].airborne = false
        toys[i].hops = 0
        pointer = p
        previous = p
        let f = toys[i].forward
        let offset = p - toys[i].p
        localGrip = V(dot(offset, f), dot(offset, side(f)))
        samples = 0
    }
    func drag(_ p: V) {
        if held != nil && aimPoint == nil { pointer = p }
    }

    private func pull(_ t: inout Toy) {
        trail[samples % trail.count] = t.p
        samples += 1
        let lever = t.forward * localGrip.x + side(t.forward) * localGrip.y
        let q = simd_clamp(pointer - lever, -t.bounds, t.bounds)
        let w: Float = t.kind == 0 ? 33 : t.kind == 2 ? 54 : 42
        let x = t.p - q
        let y = (t.v + x * w) * stepTime
        let decay = exp(-w * stepTime)
        t.p += shorten((x + y) * decay - x, 3.4 * stepTime)
        t.v = shorten((t.v - w * y) * decay, 3.4)
        t.spin += (dot(side(lever), t.v) * 0.38 / (t.r * t.r) - t.spin) * 0.11
        let height: Float = t.kind == 0 ? 0.091 : 0.14
        t.z += (height - t.z) * 0.13
        t.vertical = 0
        if t.kind != 2 {
            t.roll += (-0.19 * localGrip.y / t.r - t.roll) * 0.09
            t.pitch += (0.19 * localGrip.x / t.r - t.pitch) * 0.09
        }
        previous = pointer
        t.bank()
    }

    private func launch(_ toy: Toy) -> Toy {
        var t = toy
        let motion =
            samples < trail.count
            ? t.v : (t.p - trail[samples % trail.count]) / (Float(trail.count) * stepTime)
        t.v = shorten(motion, t.kind == 2 ? 1.7 : t.kind == 0 ? 0.82 : 1.16)
        t.z = max(0.01, t.z)
        // A held aim chooses a launch speed, never the landing point itself.
        // Keep a normal ballistic arc and allow other toys to intercept it.
        if let aimPoint, t.kind == 2 {
            let delta = aimPoint - t.p
            let d = length(delta)
            let base: Float = 0.19
            let verticalSpeed = base + sqrt(base * base + 2 * gravity * (t.z + 0.42 * d))
            t.v = shorten(delta * (gravity / verticalSpeed), 2.5)
        }
        t.vertical = t.kind == 2 ? 0.19 + 0.42 * length(t.v) : 0.21 * length(t.v)
        t.airborne = true
        t.held = false
        t.spin = signedLimit(t.spin, 8)
        return t
    }

    private func preview() -> (position: V, time: Float)? {
        guard let held, let index = toys.firstIndex(where: { $0.id == held }) else { return nil }
        var t = launch(toys[index])
        var obstacles = toys
        var ticks = 0
        repeat {
            t.fly()
            ticks += 1
            if t.z <= 0 { break }
            // Run the contact solver on a private snapshot, without playing
            // sounds, sending callbacks or mutating the live pond.
            for j in obstacles.indices where j != index {
                var b = obstacles[j]
                b.p += b.v * stepTime
                b.yaw += b.spin * stepTime
                b.v *= 0.98
                b.bank()
                if index < j { collide(&t, &b, nil) } else { collide(&b, &t, nil) }
                t.bank()
                obstacles[j] = b
            }
        } while t.z > 0 && ticks < 180
        return (t.p, Float(ticks) * stepTime)
    }
    var landing: V? { preview()?.position }
    var landingTime: Float { preview()?.time ?? 0 }

    func cancel() {
        aimPoint = nil
        if let i = toys.firstIndex(where: { $0.id == held }) {
            toys[i].held = false
            toys[i].v = .zero
            toys[i].spin = 0
            toys[i].vertical = 0
            toys[i].mooring = toys[i].p
        }
        held = nil
        destination = nil
        drive = .zero
        boost = false
        boosting = false
    }

    func release(_ pond: Pond, tap: Bool) {
        defer { aimPoint = nil }
        guard let i = toys.firstIndex(where: { $0.id == held }) else { return }
        held = nil
        var t = toys[i]
        if previous != pointer { pull(&t) }
        if !tap {
            toys[i] = launch(t)
            return
        }
        t.held = false
        t.z = min(t.z, 0.024)
        t.vertical = 0
        t.v *= 0.45
        switch t.kind {
        case 0:
            toys[i] = t
            horn(pond)
            return
        case 1:
            pond.onSound?("quack", t.p, 0.92)
            t.v += t.forward * 0.28
            t.pitchSpeed += 2.1
            t.vertical = 0.42
            t.airborne = true
        case 2:
            let kick = localGrip.x * t.forward + localGrip.y * side(t.forward)
            let away = length(kick) < 0.007 ? t.forward : -normalize(kick)
            t.v += away * 0.47
            t.spin = 4.5
            t.vertical = 0.98
            t.airborne = true
            pond.onSound?("bounce", t.p, 0.68)
        default:
            t.rollSpeed = 3.6
            t.song = 48
            pond.onSound?("bell", t.p, 0.91)
        }
        toys[i] = t
        pond.impulse(t.p, 0.54)
    }

    func horn(_ pond: Pond) {
        let b = boat
        call = 660
        pond.onSound?("horn", b.p, 0.95)
        pond.impulse(b.p + b.forward * b.r, 0.92)
        toys[0].pitchSpeed += 1.6
        for i in toys.indices where i > 0 && !toys[i].held {
            let delta = toys[i].p - b.p
            let d = max(length(delta), 0.001)
            let amount = clampUnit(1 - d / 0.62)
            if toys[i].kind == 1 { toys[i].song = 22 + 7 * (i % 4) }
            toys[i].v += delta * (amount * 0.28 / d)
            toys[i].rollSpeed += amount * 2.4
        }
    }

    private func updateMotor() -> V {
        var input = simd_clamp(drive, V(repeating: -1), V(repeating: 1))
        if length_squared(input) > 0.0001 { destination = nil }
        if let q = destination {
            let diff = q - boat.p
            let error = atan2(dot(diff, side(boat.forward)), dot(diff, boat.forward))
            let d = length(diff)
            if d < 0.035 {
                destination = nil
            } else {
                input.x = signedLimit(error * 3, 1)
                input.y = clampUnit(d * 5.5) * pow(max(0, cos(error)), 2)
            }
        }
        if boat.held || boat.airborne { input = .zero }
        boosting = boost && input.y > 0.15 && !cooling && fuel > 0
        if boosting {
            fuel = max(0, fuel - stepTime * 0.77)
            cooling = fuel <= 0
            recharge = cooling ? 120 : 50
        } else if recharge > 0 {
            recharge -= 1
        } else {
            fuel = min(1, fuel + stepTime * 0.42)
            if fuel == 1 { cooling = false }
        }
        return input
    }

    private func motor(_ t: inout Toy, _ input: V, _ water: V, _ pond: Pond) {
        let desiredSpeed = input.y * (input.y < 0 ? 0.32 : boosting ? 0.99 : 0.57)
        let f = t.forward
        let s = side(f)
        let relative = t.v - water
        let active = abs(input.y) > 0.001 || destination != nil
        let accel = signedLimit(
            (desiredSpeed - dot(relative, f)) * (active ? 7.4 : 2.5), boosting ? 4.7 : 3)
        t.v += (f * accel - s * dot(relative, s) * 8.5) * stepTime
        t.spin += (input.x * 3.05 - t.spin) * 0.13
        t.paddle += stepTime * (2 + 49 * abs(input.y) + (boosting ? 38 : 0))
        t.pitchSpeed += accel * stepTime * 3.6
        t.rollSpeed -= t.spin * dot(t.v, f) * stepTime * 8
        if abs(input.y) > 0.09 {
            if jetTimer <= 0 {
                let e = boosting ? 1 : 0.28 + abs(input.y) * 0.32
                pond.onSound?("waterjet", t.p - f * t.r, e)
                jetTimer = 21
            }
            // A short propeller wash pushes loose petals and foliage.
            let stern = t.p - f * t.r
            for j in pond.bodies.indices where j != pond.held && pond.bodies[j].lift <= 0 {
                let q = pond.bodies[j].p - stern
                let intensity = clampUnit(1 - length(q) / 0.17)
                if dot(q, f) < 0 && intensity > 0 {
                    pond.bodies[j].v -= f * (intensity * input.y * stepTime * (boosting ? 2.8 : 1.2))
                }
            }
        }
    }

    // Each duck follows an older duck or the tug. Ordering prevents cycles.
    private func follow(_ t: inout Toy, _ index: Int) {
        var leader = boat
        var closest = distance(leader.p, t.p)
        for i in 1..<index where toys[i].kind == 1 && !toys[i].held {
            let d = distance(toys[i].p, t.p)
            if d < closest + 0.035 {
                closest = d
                leader = toys[i]
            }
        }
        if closest <= 0.45 { t.following = 288 }
        t.following = max(0, t.following - 1)
        if call <= 0 && t.following == 0 { return }
        let trail = leader.kind == 0 ? 0.224 as Float : 0.154
        var aim = leader.p - leader.forward * trail + leader.v * 0.14
        // Swim around a leader's bow instead of pushing head-on forever.
        let aft = dot(leader.p - t.p, leader.forward)
        let lateral = side(leader.forward)
        let cross = dot(t.p - leader.p, lateral)
        let clearance = leader.radius + t.radius + 0.04
        if aft < trail * 0.46 && abs(cross) < clearance {
            aim = leader.p - leader.forward * 0.083 + lateral * (cross < 0 ? -clearance : clearance)
        }
        aim = simd_clamp(aim, -t.bounds, t.bounds)
        let delta = aim - t.p
        let angle = atan2(dot(side(t.forward), delta), dot(t.forward, delta))
        let forward = min(0.77, (call > 0 ? 0.49 : 0.32) + 0.65 * length(leader.v))
        let speed = min(forward, max(0, length(delta) - 0.02) * 3 + length(leader.v) * 0.85)
        let target = t.forward * (speed * max(0, cos(angle)))
        t.v += (target - t.v) * (stepTime * 5.4)
        if speed > 0.002 { t.spin += (signedLimit(angle * 3.2, 4) - t.spin) * 0.11 }
        t.paddle += stepTime * (4 + 28 * speed)
        t.rollSpeed += stepTime * sin(t.paddle) * speed * 12
    }

    private func sample(_ pond: Pond, _ q: V) -> Float {
        let a = (q + V(0.9, 0.5)) * Float(H) - 0.5
        let x = min(W - 2, max(0, Int(a.x)))
        let y = min(H - 2, max(0, Int(a.y)))
        let f = a - V(Float(x), Float(y))
        let i = y * W + x
        let top = pond.field[i] * (1 - f.x) + pond.field[i + 1] * f.x
        let bottom = pond.field[i + W] * (1 - f.x) + pond.field[i + W + 1] * f.x
        return signedLimit(0.024 * (top * (1 - f.y) + bottom * f.y), 0.022)
    }

    private func float(_ t: inout Toy, _ pond: Pond, _ input: V, _ i: Int) {
        let f = t.forward
        let s = side(f)
        let front = sample(pond, t.p + f * t.r * 0.72)
        let rear = sample(pond, t.p - f * t.r * 0.72)
        let left = sample(pond, t.p - s * t.radius * 0.81)
        let right = sample(pond, t.p + s * t.radius * 0.81)
        let phase = Float(t.id) * 1.63 + pond.t * 2.13
        let level = (front + rear + left + right + sample(pond, t.p)) * 0.2 + 0.0022 * sin(phase)
        let tilt = V((front - rear) / t.r, (right - left) / t.radius) * 0.6
        // A long hull straddles both sides of a tight vortex. Distribute
        // the sampled flow over its beam and length to avoid sideways jumps.
        var water = pond.current(t.p)
        if t.kind == 0 {
            let keel = pond.current(t.p + f * 0.083) + pond.current(t.p - f * 0.083)
            let beam = pond.current(t.p + s * 0.036) + pond.current(t.p - s * 0.036)
            water = (water + keel + beam) * 0.2
        }
        t.vertical += ((level - t.z) * 176 - t.vertical * 9.4) * stepTime
        t.z += t.vertical * stepTime
        t.v -= (f * tilt.x + s * tilt.y) * (stepTime * 1.6)
        if t.kind == 0 {
            motor(&t, input, water, pond)
        } else {
            let drag: Float = t.kind == 1 ? 1.15 : t.kind == 2 ? 1.9 : 2.7
            t.v += (water - t.v) * (stepTime * drag)
            let shear = pond.current(t.p + f * t.r) - pond.current(t.p - f * t.r)
            t.spin += (dot(shear, s) / (2 * t.r) - t.spin) * (stepTime * 2.8)
            if t.kind == 1 {
                let gaze = pond.pointer - t.p
                if call == 0 && pond.down && pond.held == nil && length(gaze) < 0.25 {
                    // A duck pauses paddling and watches nearby fingers. It
                    // can still be carried away by the current or called.
                    let desired = atan2(dot(gaze, s), dot(gaze, f))
                    t.spin += (signedLimit(3 * desired, 3.2) - t.spin) * 0.13
                    t.v *= 0.978
                } else {
                    follow(&t, i)
                }
            }
            if t.kind == 3 {
                t.v += (t.mooring - t.p) * (stepTime * 2.3)
                if length_squared(tilt) > 0.026 && t.hitDelay == 0 && t.song == 0 {
                    pond.onSound?("bell", t.p, clampUnit(length(tilt) * 2))
                    t.hitDelay = 58
                }
            }
        }
        if t.kind == 2 {
            t.roll -= dot(t.v, s) * stepTime * 0.76 / t.r
            t.pitch -= dot(t.v, f) * stepTime * 0.76 / t.r
        } else {
            let lean = 0.025 * sin(phase) + tilt.y
            t.rollSpeed += (68 * (lean - t.roll) - 4.8 * t.rollSpeed) * stepTime
            t.pitchSpeed += (75 * (tilt.x - t.pitch) - 5.8 * t.pitchSpeed) * stepTime
            t.roll = signedLimit(t.roll + t.rollSpeed * stepTime, 0.62)
            t.pitch = signedLimit(t.pitch + t.pitchSpeed * stepTime, 0.47)
        }
        t.p += t.v * stepTime
        t.bank()
        let motion = t.v - water
        let speed = length(motion)
        if speed > 0.046 && tick % 4 == 0 {
            let n = motion / speed
            let power = min(0.31, speed * (t.kind == 0 ? 0.34 : 0.19))
            pond.impulse(t.p + n * t.r * 0.81, -power)
            pond.impulse(t.p - n * t.r * 0.81, power)
            if t.kind == 0 {
                for sign: Float in [-1, 1] {
                    pond.impulse(t.p - n * t.r * 0.51 + side(n) * t.radius * sign, power * 0.61)
                }
            }
        }
    }

    private func land(_ t: inout Toy, _ pond: Pond) {
        let strength = clampUnit(-t.vertical * 0.64 + length(t.v) * 0.22)
        t.z = 0
        pond.impulse(t.p, strength)
        if t.hops == 0 { onLand?(t) }
        if t.kind == 2 {
            pond.onSound?("bounce", t.p, strength)
            if t.hops < 2 && t.vertical < -0.48 {
                t.hops += 1
                t.vertical *= -0.54
                t.v *= 0.78
                t.z = 0.0001
                return
            }
        } else {
            pond.onSound?(t.kind == 3 ? "bell" : "drop", t.p, strength)
        }
        t.airborne = false
        t.mooring = t.p
        t.vertical *= 0.23
        t.v *= 0.72
        t.rollSpeed += t.spin * 0.44
    }

    private func collide(_ a: inout Toy, _ b: inout Toy, _ pond: Pond?) {
        let d = b.p - a.p
        let r = a.radius + b.radius
        let delta = d - a.lever(to: b.p)  // the only capsule is index zero
        let gap = SIMD3<Float>(delta.x, delta.y, b.z - a.z)
        let d2 = length_squared(gap)
        guard d2 < r * r else { return }
        let n = d2 > 1e-10 ? gap / sqrt(d2) : SIMD3<Float>(1, 0, 0)
        let dir = V(n.x, n.y)
        let invA = 1 / a.mass
        let invB = 1 / b.mass
        let m = 1 / (invA + invB)
        let overlap = (r - sqrt(d2)) * m
        a.p -= dir * overlap * invA
        b.p += dir * overlap * invB
        let va = SIMD3<Float>(a.v.x, a.v.y, a.vertical)
        let vb = SIMD3<Float>(b.v.x, b.v.y, b.vertical)
        let speed = dot(va - vb, n)
        guard speed > 0 else { return }
        let ball = a.kind == 2 || b.kind == 2
        let impulse = min(4.6, (ball ? 1.72 : 1.33) * speed * m)
        a.v -= dir * impulse * invA
        b.v += dir * impulse * invB
        a.vertical -= n.z * impulse * invA
        b.vertical += n.z * impulse * invB
        a.spin -= dot(side(a.lever(to: b.p)), dir) * impulse * invA / (0.44 * a.r * a.r)
        b.rollSpeed += dot(dir, side(b.forward)) * speed * 4
        if let pond, speed > 0.085 && a.hitDelay <= 0 && b.hitDelay <= 0 {
            let sound = (a.kind == 3 || b.kind == 3) ? "bell" : ball ? "bounce" : "collision"
            pond.onSound?(sound, (a.p + b.p) * 0.5, clampUnit(speed * 1.5))
            a.hitDelay = 18
            b.hitDelay = 18
        }
    }

    private func brushLeaves(_ t: inout Toy, _ pond: Pond) {
        if t.z > 0.036 { return }
        for j in pond.bodies.indices where j != pond.held && pond.bodies[j].lift == 0 {
            var leaf = pond.bodies[j]
            let arm = t.lever(to: leaf.p)
            let d = leaf.p - t.p - arm
            let reach = t.radius + leaf.radius
            let d2 = length_squared(d)
            if d2 > reach * reach { continue }
            let n = d2 > 1e-10 ? d / sqrt(d2) : side(t.forward)
            let share = t.mass / (leaf.mass + t.mass)
            let overlap = reach - sqrt(d2)
            t.p -= n * overlap * (1 - share)
            leaf.p += n * overlap * share
            leaf.p = simd_clamp(leaf.p, -V(0.9, 0.5) + leaf.extent, V(0.9, 0.5) - leaf.extent)
            let speed = max(0, dot(t.v - leaf.v, n))
            let dv = speed * (t.kind == 2 ? 1.42 : 1.13)
            t.v -= n * dv * (1 - share)
            leaf.v += n * dv * share
            leaf.spin += dot(side(n), t.v - leaf.v) * 0.22 / leaf.r
            if speed > 0.17 && leaf.lastHit < pond.tick - 17 {
                pond.onSound?(leaf.kind == 5 ? "chime" : "collision", leaf.p, clampUnit(speed))
                leaf.lastHit = pond.tick
                pond.impulse(leaf.p, min(0.52, speed))
            }
            pond.bodies[j] = leaf
        }
    }

    func step(_ pond: Pond) {
        tick += 1
        call = max(0, call - 1)
        jetTimer = max(0, jetTimer - 1)
        let input = updateMotor()
        for i in toys.indices {
            var t = toys[i]
            t.hitDelay = max(0, t.hitDelay - 1)
            if t.song > 0 {
                t.song -= 1
                if t.kind == 1 && t.song == 0 { pond.onSound?("quack", t.p, 0.48) }
                if t.kind == 3 && (t.song == 24 || t.song == 0) {
                    pond.onSound?("bell", t.p, t.song == 24 ? 0.68 : 0.5)
                    pond.impulse(t.p, 0.31)
                }
            }
            if t.held {
                pull(&t)
                if samples == 6 {
                    pond.onSound?("lift", t.p, 0.63)
                    pond.impulse(t.p, 0.44)
                }
            } else if t.airborne {
                t.fly()
                if t.kind == 2 {
                    t.roll -= dot(t.v, side(t.forward)) * stepTime * 0.58 / t.r
                    t.pitch -= dot(t.v, t.forward) * stepTime * 0.58 / t.r
                }
                if t.z <= 0 { land(&t, pond) }
            } else {
                float(&t, pond, input, i)
            }
            t.spin = signedLimit(t.spin, 9)
            t.yaw += t.spin * stepTime
            toys[i] = t
        }
        for i in toys.indices where !toys[i].held {
            var a = toys[i]
            for j in (i + 1)..<toys.count where !toys[j].held {
                var b = toys[j]
                collide(&a, &b, pond)
                b.bank()
                toys[j] = b
            }
            brushLeaves(&a, pond)
            a.v = shorten(a.v, 2.1)
            a.bank()
            toys[i] = a
        }
    }
}
