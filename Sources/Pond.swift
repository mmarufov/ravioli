import Foundation
import simd

typealias V = SIMD2<Float>
typealias Q = SIMD4<Float>
let W = 360
let H = 200
private let bounds = V(0.9, 0.5)
private let dt: Float = 1 / 120
private func cross2(_ a: V, _ b: V) -> Float { a.x * b.y - a.y * b.x }
private func turn(_ a: V) -> V { V(-a.y, a.x) }
private func limited(_ v: V, _ cap: Float) -> V {
    let s = length_squared(v)
    return s > cap * cap ? v * (cap / sqrt(s)) : v
}

struct Body {
    var p: V
    var v: V = .zero
    var r: Float
    var angle: Float
    var kind: Int
    var lift: Float = 0
    var spin: Float = 0
    var vertical: Float = 0
    var skips = 0
    var lastHit = -120
    var axis: V { V(cos(angle), sin(angle)) }

    // Pads carry more water than dry leaves. Mass is relative to a small maple.
    var mass: Float {
        let area = (r / 0.04) * (r / 0.04)
        return max(0.16, area * (kind == 0 || kind == 5 ? 1.6 : kind == 2 ? 0.72 : 1))
    }
    var radius: Float { r * (kind == 5 ? 1.414214 : kind == 0 ? 0.95 : kind == 3 ? 0.85 : 0.76) }
    // A square base projects the same half-width onto both world axes.
    var extent: Float { kind == 5 ? r * (abs(cos(angle)) + abs(sin(angle))) : r }

    func contains(_ q: V) -> Bool {
        let d = (q - p) / (r * (1 + 0.15 * lift))
        if kind == 5 { return max(abs(dot(axis, d)), abs(cross2(axis, d))) <= 1 }
        guard kind != 4, length_squared(d) <= 1 else { return false }
        let along = dot(d, axis)
        let across = cross2(axis, d)
        if kind == 0 { return length_squared(d) < 0.91 && abs(across) >= 0.14 * along }
        let minor: Float = kind == 2 ? 0.70 : kind == 1 ? 0.83 : 1
        return along * along + across * across / (minor * minor) <= 1
    }
}

// Circle proxies for soft foliage. For a rigid lantern, test both face axes
// and the closest corner to a circular neighbor. Resolve along the axis with
// least penetration, preserving the square silhouette as it turns.
private func separation(_ a: Body, _ b: Body, _ delta: V) -> (V, Float) {
    if a.kind != 5 && b.kind != 5 {
        let d = length(delta)
        return (d < 1e-6 ? V(1, 0) : delta / d, d - a.radius - b.radius)
    }
    func support(_ body: Body, _ n: V) -> Float {
        guard body.kind == 5 else { return body.radius }
        return body.r * (abs(dot(body.axis, n)) + abs(cross2(body.axis, n)))
    }
    var gap: Float = -.infinity
    var normal = V(1, 0)
    func test(_ u: V) {
        let x = dot(delta, u)
        let distance = abs(x) - support(a, u) - support(b, u)
        if distance > gap {
            gap = distance
            normal = x < 0 ? -u : u
        }
    }
    if a.kind == 5 {
        test(a.axis)
        test(turn(a.axis))
    }
    if b.kind == 5 {
        test(b.axis)
        test(turn(b.axis))
    }
    if a.kind != 5 || b.kind != 5 {
        let box = a.kind == 5 ? a : b
        let x = box.axis
        let y = turn(x)
        let nearest = x * min(box.r, max(-box.r, dot(delta, x))) + y * min(box.r, max(-box.r, dot(delta, y)))
        if distance_squared(delta, nearest) > 1e-10 { test(normalize(delta - nearest)) }
    }
    return (normal, gap)
}

struct RNG {
    var state: UInt64 = 2349
    mutating func unit() -> Float {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Float(state >> 40) / 16_777_216
    }
}

// The curl of a scalar stream function gives horizontal motion without a
// pressure solve. A stroke deposits a pair of opposite rotating lobes. Their
// return flow persists after the hand leaves, then diffuses and dies away.
private struct Current {
    static let width = 73, height = 41
    var psi = [Float](repeating: 0, count: width * height)
    var temp = [Float](repeating: 0, count: width * height)

    mutating func advectStroke(_ p: V, _ displacement: V) {
        let a = (p + bounds) * 40
        let lo = max(Int(a.y) - 5, 1)
        let hi = min(Int(a.y) + 5, Self.height - 2)
        let left = max(Int(a.x) - 5, 1)
        let right = min(Int(a.x) + 5, Self.width - 2)
        guard lo <= hi, left <= right else { return }
        for y in lo...hi {
            for x in left...right {
                let d = V(Float(x), Float(y)) - a
                let k = max(0, 1 - length_squared(d) / 25)
                let i = y * Self.width + x
                psi[i] = min(0.026, max(-0.026, psi[i] + cross2(d, displacement) * 0.1 * k * k))
            }
        }
    }
    mutating func step() {
        for y in 1..<(Self.height - 1) {
            for x in 1..<(Self.width - 1) {
                let i = y * Self.width + x
                let neighbors = psi[i + 1] + psi[i - 1] + psi[i + Self.width] + psi[i - Self.width]
                temp[i] = psi[i] * 0.967 + neighbors * 0.007
            }
        }
        swap(&psi, &temp)
    }
    func sample(_ p: V) -> V {
        let a = simd_clamp((p + bounds) * 40, V(repeating: 1), V(70.999, 38.999))
        let i = Int(a.y) * Self.width + Int(a.x)
        let f = a - floor(a)
        func curl(_ j: Int) -> V {
            V(psi[j - Self.width] - psi[j + Self.width], psi[j + 1] - psi[j - 1]) * 20
        }
        let top = curl(i) * (1 - f.x) + curl(i + 1) * f.x
        let bot = curl(i + Self.width) * (1 - f.x) + curl(i + Self.width + 1) * f.x
        return top * (1 - f.y) + bot * f.y
    }
}

// Zero-integral brush. A depression redistributes liquid into a raised rim.
// Each stamp is split over four centers to preserve subcell motion.
private struct Brush {
    struct Sample {
        var dx, dy: Int
        var weight: Float
    }
    var taps = [Sample]()
    init(_ radius: Int) {
        var rim: Float = 0
        var mass: Float = 0
        for y in -radius...radius {
            for x in -radius...radius {
                let k = 1 - Float(x * x + y * y) / Float(radius * radius)
                if k <= 0 { continue }
                mass += k * k * k * k
                rim += k * k * (1 - k)
                taps.append(Sample(dx: x, dy: y, weight: k))
            }
        }
        for i in taps.indices {
            let k = taps[i].weight
            taps[i].weight = k * k * (k * k - (1 - k) * mass / rim)
        }
    }
}

/// Call step() at 120 Hz. Positions and launch velocities are measured in
/// pond heights and pond heights per second. Remap screen coordinates first.
/// Set rainTarget and duskTarget, render with rain and dusk. onSound reports
/// the actual contact position and normalized intensity at the impact tick.
/// The original 22 render indices are stable. Dynamic indices may change
/// when the pool recycles particles, including during a drag.
final class Pond {
    var field = [Float](repeating: 0, count: W * H)
    private var prev = [Float](repeating: 0, count: W * H)
    private var stream = Current()
    private static let brushes = [Brush(3), Brush(5), Brush(8)]
    private static let bodyLimit = 44
    private var originalCount = 0
    var bodies = [
        Body(p: V(-0.56, -0.29), r: 0.087, angle: 0.45, kind: 0),
        Body(p: V(-0.46, -0.18), r: 0.055, angle: 2.3, kind: 0),
        Body(p: V(0.47, 0.26), r: 0.073, angle: 1.7, kind: 0),
        Body(p: V(-0.22, 0.11), r: 0.044, angle: 0.4, kind: 1),
        Body(p: V(0.29, -0.13), r: 0.036, angle: 2.1, kind: 1),
        Body(p: V(0.04, 0.32), r: 0.022, angle: 1.2, kind: 2),
        Body(p: V(-0.701, -0.232), r: 0.062, angle: 2.18, kind: 0),
        Body(p: V(-0.385, -0.355), r: 0.079, angle: 1.99, kind: 0),
        Body(p: V(-0.667, -0.397), r: 0.048, angle: 0.13, kind: 0),
        Body(p: V(0.633, 0.327), r: 0.097, angle: 3.78, kind: 0),
        Body(p: V(0.549, 0.139), r: 0.051, angle: -0.43, kind: 0),
        Body(p: V(-0.582, -0.154), r: 0.055, angle: -0.35, kind: 3),
        Body(p: V(0.424, 0.389), r: 0.062, angle: 0.62, kind: 3),
        Body(p: V(-0.648, 0.245), r: 0.030, angle: 2.39, kind: 1),
        Body(p: V(0.584, -0.305), r: 0.046, angle: 0.89, kind: 1),
        Body(p: V(-0.346, -0.177), r: 0.014, angle: 1.33, kind: 2),
        Body(p: V(-0.303, -0.18), r: 0.011, angle: 0.62, kind: 2),
        Body(p: V(-0.508, -0.094), r: 0.015, angle: -1.31, kind: 2),
        Body(p: V(0.323, 0.29), r: 0.017, angle: -0.32, kind: 2),
        Body(p: V(0.293, 0.325), r: 0.013, angle: 1.53, kind: 2),
        Body(p: V(0.68, 0.086), r: 0.018, angle: 2.13, kind: 2),
        Body(p: V(0.112, -0.365), r: 0.013, angle: 2.91, kind: 2),
    ]
    var held: Int?
    var pointer = V.zero
    var down = false
    var rain: Float = 0, rainTarget: Float = 0
    var dusk: Float = 0, duskTarget: Float = 0
    var tick = 0
    var t: Float { Float(tick) / 120 }
    var rng = RNG()
    var onSound: ((String, V, Float) -> Void)?
    private var lastPoint = V.zero
    private var offset = V.zero
    private var lastGlide = -120
    private var trail = [V](repeating: .zero, count: 4)
    private var samples = 0

    init() { originalCount = bodies.count }

    private func sound(_ name: String, _ p: V, _ intensity: Float) {
        onSound?(name, p, min(1, max(0, intensity)))
    }
    func pick(_ q: V) -> Int? {
        var top: Int?
        for i in bodies.indices where bodies[i].contains(q) {
            if bodies[i].lift >= (top.map { bodies[$0].lift } ?? 0) { top = i }
        }
        return top
    }
    func press(_ q: V) {
        if down { cancel() }
        down = true
        pointer = simd_clamp(q, -bounds, bounds)
        lastPoint = pointer
        samples = 0
        held = pick(pointer)
        if let i = held {
            let b = bodies[i]
            offset = V(dot(b.axis, pointer - b.p), cross2(b.axis, pointer - b.p))
            stamp(b.p, 0.35, b.kind == 0 ? 2 : 1)
            sound("lift", b.p, 0.45 + b.r * 4)
        } else {
            stamp(pointer, 0.98, 1)
            sound("touch", pointer, 0.69)
        }
    }
    func drag(_ q: V) {
        if down { pointer = simd_clamp(q, -bounds, bounds) }
    }
    func release() {
        guard down else { return }
        if held == nil { stroke() }
        if let i = held {
            if lastPoint != pointer { pull(&bodies[i]) }
            // Estimate speed from body travel over 1/30 s. This spans whole
            // 30, 60 and 120 Hz input periods, avoiding the last tick's bias.
            let v =
                samples >= trail.count
                ? (bodies[i].p - trail[samples % trail.count]) / (Float(trail.count) * dt)
                : bodies[i].v
            bodies[i].v = limited(v, 1.25)
            bodies[i].vertical = min(0, bodies[i].vertical)
        }
        down = false
        held = nil
    }
    func cancel() {
        if let i = held {
            bodies[i].v = .zero
            bodies[i].vertical = 0
            bodies[i].spin = 0
        }
        down = false
        held = nil
    }

    private func makeRoom() {
        guard bodies.count >= Self.bodyLimit else { return }
        let extras = originalCount..<bodies.count
        if let i = extras.first(where: { $0 != held && bodies[$0].kind != 5 })
            ?? extras.first(where: { $0 != held })
        {
            remove(i)
        }
    }
    private func remove(_ i: Int) {
        if let h = held, i < h { held = h - 1 }
        bodies.remove(at: i)
    }
    func shed(_ p: V) {
        let q = simd_clamp(p, -bounds, bounds)
        for j in 0..<4 {
            makeRoom()
            let angle = (Float(j) + 0.6 * rng.unit()) * .pi / 2
            let dir = V(cos(angle), sin(angle))
            let r = 0.012 + 0.006 * rng.unit()
            let pos = simd_clamp(q + dir * 0.023, -bounds + r, bounds - r)
            bodies.append(
                Body(
                    p: pos, v: dir * (0.12 + 0.24 * rng.unit()) + current(q),
                    r: r, angle: angle, kind: 2, lift: 0.15, spin: 4 * rng.unit() - 2,
                    vertical: 3.9 + 1.8 * rng.unit()))
        }
        stamp(q, 0.57, 2)
        sound("bloom", q, 0.86)
    }
    func toss(_ p: V, _ velocity: V) {
        makeRoom()
        let q = simd_clamp(p, -bounds + 0.014, bounds - 0.014)
        let v = limited(velocity, 1.45)
        bodies.append(
            Body(
                p: q, v: v, r: 0.014, angle: atan2(v.y, v.x), kind: 4,
                lift: 0.48, spin: 9, vertical: 1.9 + length(v)))
    }
    func lantern(_ p: V) {
        let lights = bodies.indices.filter { bodies[$0].kind == 5 }
        if lights.count >= 6, let oldest = lights.first(where: { $0 != held }) {
            remove(oldest)
        }
        makeRoom()
        var lamp = Body(
            p: p, v: current(p), r: 0.046, angle: (rng.unit() - 0.5) * 1.25, kind: 5,
            lift: 0.32, spin: (rng.unit() - 0.5) * 0.5)
        bank(&lamp)
        bodies.append(lamp)
    }
    func current(_ p: V) -> V {
        let breeze = V(sin(0.63 * t + p.y * 7), cos(0.57 * t - p.x * 6))
        return stream.sample(p) + breeze * (0.006 + 0.006 * rain)
    }
    func impulse(_ q: V, _ amp: Float) { stamp(q, amp, 1) }

    private func stamp(_ q: V, _ strength: Float, _ brush: Int) {
        let a = (simd_clamp(q, -bounds, bounds) + bounds) * Float(H) - 0.5
        let base = floor(a)
        let x = Int(base.x)
        let y = Int(base.y)
        let f = a - base
        // A burst of simultaneous releases can strike the same cell. Limit
        // the whole source against the local vertical speed so the rim and
        // center still balance even when many hits coincide.
        let k = min(W - 2, max(1, Int(a.x + 0.5))) + W * min(H - 2, max(1, Int(a.y + 0.5)))
        let sign: Float = strength > 0 ? 1 : -1
        let remaining = 1.3 + sign * (field[k] - prev[k])
        if remaining <= 0 { return }
        let amp = sign * min(remaining, abs(strength))
        let a0 = amp * (1 - f.x) * (1 - f.y)
        let a1 = amp * f.x * (1 - f.y)
        let a2 = amp * (1 - f.x) * f.y
        let a3 = amp * f.x * f.y
        // Keep both bilinear taps inside the reflecting interior. Clipped rim
        // weights accumulate at the bank rather than disappearing.
        for tap in Self.brushes[brush].taps {
            let i = min(W - 3, max(1, x + tap.dx)) + min(H - 3, max(1, y + tap.dy)) * W
            let w = tap.weight
            field[i] -= a0 * w
            field[i + 1] -= a1 * w
            field[i + W] -= a2 * w
            field[i + W + 1] -= a3 * w
        }
    }

    // Sweep once per tick so repeated mouse events at rest add no energy.
    private func stroke() {
        let delta = pointer - lastPoint
        let d = length(delta)
        guard d > 0.00001 else { return }
        let count = max(1, Int(ceil(d * 110)))
        let step = delta / Float(count)
        let strength = min(1, 0.04 / d)
        for i in 1...count {
            let q = lastPoint + step * Float(i)
            stream.advectStroke(q, step * strength)
            stamp(q, min(0.7, d * 39 * strength) / Float(count), 1)
        }
        if tick - lastGlide > 12 && d > 0.001 {
            sound("glide", pointer, min(0.79, d * 35))
            lastGlide = tick
        }
        lastPoint = pointer
    }

    private func pull(_ b: inout Body) {
        // Exact critically damped spring for the current target. The cursor
        // remains on the grabbed point as off-center torque turns the object.
        trail[samples % trail.count] = b.p
        samples += 1
        let lever = b.axis * offset.x + turn(b.axis) * offset.y
        let diff = b.p - simd_clamp(pointer - lever, -bounds + b.extent, bounds - b.extent)
        let w: Float = b.kind == 0 || b.kind == 5 ? 32 : b.kind == 2 ? 61 : 48
        let c = b.v + w * diff
        let decay = exp(-w * dt)
        b.p += limited((diff + c * dt) * decay - diff, 3.2 * dt)
        b.v = limited((b.v - w * c * dt) * decay, 3.2)
        b.spin += (cross2(lever, b.v) * 0.25 / (b.r * b.r) - b.spin) * 0.12
        b.lift += (1 - b.lift) * 0.15
        b.vertical = 0
        lastPoint = pointer
    }

    private func ride(_ b: inout Body) {
        let flow = current(b.p)
        let rel = flow - b.v
        let rate: Float = b.kind == 0 ? 2.2 : b.kind == 2 ? 8.4 : b.kind == 5 ? 3.2 : 4.1
        b.v += rel * min(0.45, dt * (rate + length(rel) * 5))
        // A wave lifts one end first. Its pressure gradient gives a short
        // kick even after the surrounding circulation has stopped.
        let a = (b.p + bounds) * Float(H)
        let i = min(H - 2, max(1, Int(a.y))) * W + min(W - 2, max(1, Int(a.x)))
        let slope = V(field[i + 1] - field[i - 1], field[i + W] - field[i - W])
        b.v -= limited(slope, 0.8) * (dt * rate * 0.55)
        let axis = b.axis
        let shear = current(b.p + b.r * axis) - current(b.p - b.r * axis)
        b.spin += (cross2(axis, shear) / (2 * b.r) - b.spin) * min(1, rate * dt)
        if b.kind == 5 { b.spin *= 0.987 }
        if (tick & 3) == 0 && length_squared(rel) > 0.0009 {
            let wake = limited(-rel, 0.7)
            let d = normalize(wake) * b.radius * 0.75
            let power = length(wake) * min(0.23, b.r * 4)
            stamp(b.p + d, -power, 0)
            stamp(b.p - d, power, 0)
            stream.advectStroke(b.p, wake * (dt * 0.7))
        }
    }

    // Return false when a stone runs out of speed and sinks.
    private func flight(_ b: inout Body) -> Bool {
        let stone = b.kind == 4
        let g: Float = stone ? 52 : b.kind == 2 ? 20 : 35
        b.vertical -= g * dt
        b.lift = min(1, b.lift + b.vertical * dt)
        b.v *= stone ? 0.999 : b.kind == 2 ? 0.976 : 0.994
        if b.lift > 0 { return true }
        let speed = length(b.v)
        let impact = min(1, -b.vertical * 0.067 + speed * 0.32)
        if stone {
            b.skips += 1
            let rebound = speed > 0.27 && b.skips < 6
            stamp(b.p, impact * 1.32, 1)
            stream.advectStroke(b.p, b.v * 0.035)
            sound(rebound ? "skip" : "drop", b.p, impact)
            // Spend the remainder of this step on the outgoing arc, keeping
            // the stone out of the floating-body solver between bounces.
            let remainder = b.lift / b.vertical
            b.vertical *= -0.78
            b.lift = max(0.00001, b.vertical * remainder)
            b.v *= 0.75
            b.spin *= 0.85
            return rebound
        }
        b.lift = 0
        let energy = min(1, impact * (0.42 + 7 * b.r))
        stamp(b.p, energy * 0.85, b.kind == 0 ? 2 : b.kind == 2 ? 0 : 1)
        sound(b.kind == 5 ? "chime" : "drop", b.p, energy)
        b.vertical = 0
        b.v *= b.kind == 2 ? 0.53 : 0.82
        return true
    }
    private func bank(_ b: inout Body) {
        let edge = bounds - b.extent
        for axis in 0..<2 where abs(b.p[axis]) > edge[axis] {
            let sign: Float = b.p[axis] < 0 ? -1 : 1
            b.p[axis] = edge[axis] * sign
            if b.v[axis] * sign > 0 {
                b.v[axis] *= -0.52
                b.spin *= 0.75
            }
        }
    }

    private func contacts() {
        for i in bodies.indices where i != held && bodies[i].lift <= 0 {
            var a = bodies[i]
            for j in (i + 1)..<bodies.count where j != held && bodies[j].lift <= 0 {
                var b = bodies[j]
                let delta = b.p - a.p
                let reach = a.radius + b.radius
                let d2 = length_squared(delta)
                if d2 > (reach + 0.034) * (reach + 0.034) { continue }
                let (n, gap) = separation(a, b, delta)
                let ia = 1 / a.mass
                let ib = 1 / b.mass
                let m = 1 / (ia + ib)
                if gap > 0 {
                    // Short-range meniscus attraction lets loose petals form
                    // little rafts until a passing current tears them apart.
                    if a.kind == 2 || b.kind == 2 {
                        let pull = n * (m * dt * 0.31 * (1 - gap / 0.034))
                        a.v += ia * pull
                        b.v -= ib * pull
                        bodies[j] = b
                    }
                    continue
                }
                let correction = n * (-gap * m)
                a.p -= correction * ia
                b.p += correction * ib
                let speed = dot(a.v - b.v, n)
                if speed > 0 {
                    let tangent = turn(n)
                    let slip = dot(a.v - b.v, tangent) + a.spin * a.radius + b.spin * b.radius
                    let friction = min(0.32 * speed, max(-0.32 * speed, slip / 3))
                    let impulse = m * ((speed * 1.24) * n + friction * tangent)
                    a.v -= ia * impulse
                    b.v += ib * impulse
                    a.spin -= 2 * ia * m * friction / a.radius
                    b.spin -= 2 * ib * m * friction / b.radius
                    if speed > 0.075 && tick - max(a.lastHit, b.lastHit) > 13 {
                        a.lastHit = tick
                        b.lastHit = tick
                        let p = a.p + n * a.radius
                        sound("collision", p, speed * 1.4)
                        stamp(p, min(0.52, speed * 0.5), 1)
                    }
                }
                bank(&b)
                bodies[j] = b
            }
            bank(&a)
            bodies[i] = a
        }
    }

    func step() {
        tick += 1
        rain += (rainTarget - rain) * 0.012
        dusk += (duskTarget - dusk) * 0.012
        if rng.unit() < rain * 0.28 {
            let q = V(1.8 * rng.unit() - 0.9, rng.unit() - 0.5)
            let energy = (0.13 + rng.unit() * 0.36) * sqrt(rain)
            stamp(q, energy, 0)
            if energy > 0.36 { sound("rain", q, energy) }
        }
        if down && held == nil { stroke() }
        stream.step()
        for i in bodies.indices.reversed() {
            var b = bodies[i]
            if held == i {
                pull(&b)
            } else {
                if b.lift <= 0 { ride(&b) }
                b.v = limited(b.v, 1.5)
                b.p += b.v * dt
                bank(&b)
                if b.lift > 0 && !flight(&b) {
                    remove(i)
                    continue
                }
            }
            b.spin = min(9, max(-9, b.spin))
            b.angle += b.spin * dt
            if b.kind == 5 { bank(&b) }
            bodies[i] = b
        }
        contacts()
        waves()
    }

    private func waves() {
        // Reflecting ghost cells isolate the banks. The interior uses the
        // five-point wave stencil with 2 * Courant² = 0.56, safely below 1.
        // Updating only the interior keeps the ghost columns out of the sum.
        field.withUnsafeMutableBufferPointer { h in
            prev.withUnsafeMutableBufferPointer { old in
                let a = h.baseAddress!
                let b = old.baseAddress!
                for y in 1..<(H - 1) {
                    let start = y * W
                    a[start] = a[start + 1]
                    a[start + W - 1] = a[start + W - 2]
                }
                for x in 1..<(W - 1) {
                    a[x] = a[x + W]
                    a[x + W * (H - 1)] = a[x + W * (H - 2)]
                }
                for y in 1..<(H - 1) {
                    for i in (y * W + 1)..<(y * W + W - 1) {
                        let lap = a[i - 1] + a[i + 1] + a[i - W] + a[i + W] - 4 * a[i]
                        b[i] = min(6, max(-6, a[i] + (a[i] - b[i]) * 0.987 + 0.28 * lap))
                    }
                }
            }
        }
        swap(&field, &prev)
    }
}
