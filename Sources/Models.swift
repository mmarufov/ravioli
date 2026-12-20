import Foundation
import simd

struct ToyVertex {
    var position, normal, color: SIMD3<Float>
    var material: Float
}
struct ToyMesh {
    var vertices = [ToyVertex]()
    var indices = [UInt32]()
}

enum ToyModels {
    static func make(_ kind: Int) -> ToyMesh {
        let shop = ToyWorkshop()
        switch kind {
        case 0: shop.tug()
        case 1: shop.duck()
        case 2: shop.ball()
        case 3: shop.buoy()
        case 4: shop.star()
        default: break
        }
        return shop.mesh
    }
}

private typealias P3 = SIMD3<Float>
private let right3 = P3(1, 0, 0)
private let near3 = P3(0, 1, 0)
private let up3 = P3(0, 0, 1)
private let tau3 = 2 * Float.pi

private struct Enamel {
    let color: P3
    let material: Float
    init(_ rgb: Int, _ surface: Float = 1) {
        color = P3(Float((rgb >> 16) & 255), Float((rgb >> 8) & 255), Float(rgb & 255)) / 255
        material = surface
    }
}

// A small woodworking kit. All profiles have their own normals at color
// boundaries and every triangle faces its exterior, including mirrored parts.
private final class ToyWorkshop {
    var mesh = ToyMesh()
    let cream = Enamel(0xffefc7), pearl = Enamel(0xfff9e9)
    let red = Enamel(0xdd251f), scarlet = Enamel(0xff4729), wine = Enamel(0x8d1d25)
    let navy = Enamel(0x102c44), teal = Enamel(0x197385), ink = Enamel(0x101927)
    let wood = Enamel(0xc67838, 0), cedar = Enamel(0x8b492a, 0)
    let brass = Enamel(0xffbc41, 2), bronze = Enamel(0xab5414, 2), gilt = Enamel(0xffdf75, 2)
    let lemon = Enamel(0xffd321), honey = Enamel(0xf39918)

    private func vertex(_ p: P3, _ normal: P3, _ paint: Enamel) -> UInt32 {
        let index = UInt32(mesh.vertices.count)
        mesh.vertices.append(
            ToyVertex(position: p, normal: normal, color: paint.color, material: paint.material))
        return index
    }
    private func triangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
        let v = mesh.vertices[Int(a)]
        let w = mesh.vertices[Int(b)]
        let x = mesh.vertices[Int(c)]
        let face = cross(w.position - v.position, x.position - v.position)
        if length_squared(face) < 1e-16 { return }
        if dot(face, v.normal + w.normal + x.normal) > 0 {
            mesh.indices.append(contentsOf: [a, b, c])
        } else {
            mesh.indices.append(contentsOf: [a, c, b])
        }
    }
    private func grid(
        _ cols: Int, _ rows: Int, _ paint: Enamel,
        _ sample: (Float, Float) -> (P3, P3)
    ) {
        var line = [UInt32](repeating: 0, count: cols + 1)
        for j in 0...rows {
            var previous: UInt32 = 0
            for i in 0...cols {
                let (p, n) = sample(Float(i) / Float(cols), Float(j) / Float(rows))
                let id = vertex(p, normalize(n), paint)
                if j > 0 && i > 0 {
                    triangle(previous, line[i], id)
                    triangle(previous, id, id - 1)
                }
                previous = line[i]
                line[i] = id
            }
        }
    }
    private func facet(_ a: P3, _ b: P3, _ c: P3, _ outward: P3, _ color: Enamel) {
        var n = normalize(cross(b - a, c - a))
        if dot(n, outward) < 0 { n = -n }
        triangle(vertex(a, n, color), vertex(b, n, color), vertex(c, n, color))
    }
    private func axes(_ axis: P3) -> (P3, P3, P3) {
        let n = normalize(axis)
        let u = normalize(cross(abs(n.z) > 0.94 ? near3 : up3, n))
        return (u, cross(n, u), n)
    }
    private func oval(
        _ center: P3, _ radii: P3, _ paint: Enamel,
        _ columns: Int = 16, _ rows: Int = 9, axis: P3 = up3
    ) {
        let (u, v, w) = axes(axis)
        grid(columns, rows, paint) { a, b in
            let t = a * tau3
            let l = (b - 0.5) * Float.pi
            let d = P3(cos(t) * cos(l), sin(t) * cos(l), sin(l))
            let p = d * radii
            let n = d / radii
            return (center + u * p.x + v * p.y + w * p.z, u * n.x + v * n.y + w * n.z)
        }
    }
    // Turn a radial profile on an arbitrary axis. Each pair is (radius, height).
    private func lathe(
        _ base: P3, _ axis: P3, _ steps: Int, _ profile: [(Float, Float)],
        _ paint: Enamel, smooth: Bool = true
    ) {
        let (u, v, n) = axes(axis)
        func slope(_ j: Int) -> SIMD2<Float> {
            let a = profile[j]
            let b = profile[j + 1]
            return normalize(SIMD2<Float>(b.1 - a.1, a.0 - b.0))
        }
        for j in 0..<(profile.count - 1) {
            let a = profile[j]
            let b = profile[j + 1]
            let m = slope(j)
            let start = smooth && j > 0 ? normalize(m + slope(j - 1)) : m
            let end = smooth && j + 2 < profile.count ? normalize(m + slope(j + 1)) : m
            grid(steps, 1, paint) { s, t in
                let radial = u * cos(s * tau3) + v * sin(s * tau3)
                let q = t > 0 ? b : a
                let norm = t > 0 ? end : start
                return (base + radial * q.0 + n * q.1, radial * norm.x + n * norm.y)
            }
        }
    }
    private func rod(_ p: P3, _ q: P3, _ r: Float, _ paint: Enamel, _ steps: Int = 10) {
        let d = length(q - p)
        lathe(p, q - p, steps, [(0, 0), (r, 0), (r, d), (0, d)], paint, smooth: false)
    }
    private func ring(
        _ center: P3, _ axis: P3, _ radius: Float, _ thickness: Float, _ paint: Enamel,
        _ steps: Int = 20, _ slices: Int = 7, from: Float = 0, to: Float = tau3
    ) {
        let (u, v, n) = axes(axis)
        grid(steps, slices, paint) { s, t in
            let a = from + (to - from) * s
            let b = t * tau3
            let radial = u * cos(a) + v * sin(a)
            let normal = radial * cos(b) + n * sin(b)
            return (center + radial * radius + normal * thickness, normal)
        }
    }
    // Rectangle with rounded corners and a rolled edge, dimensioned by half extents.
    private func block(_ c: P3, _ half: P3, _ round: Float, _ paint: Enamel, axis: P3 = up3) {
        let (u, v, n) = axes(axis)
        let r = min(round, half.x * 0.98, half.y * 0.98)
        let bevel = min(half.z * 0.76, r * 0.8)
        let radii: [(Float, Float, Float)] = [
            (r - bevel, -half.z, -1), (r, -half.z + bevel, 0),
            (r, half.z - bevel, 0), (r - bevel, half.z, 1),
        ]
        let segments = 3
        let steps = 4 * (segments + 1)
        var bottom = [UInt32]()
        var top = [UInt32]()
        for (k, level) in radii.enumerated() {
            let start = UInt32(mesh.vertices.count)
            for i in 0..<steps {
                let corner = i / (segments + 1)
                let a = (Float(corner) + Float(i % (segments + 1)) / Float(segments)) * Float.pi / 2
                let radial = u * cos(a) + v * sin(a)
                let dx = (half.x - r) * (corner == 0 || corner == 3 ? 1 : -1)
                let dy = (half.y - r) * (corner < 2 ? 1 : -1)
                let p = c + u * dx + v * dy + radial * level.0 + n * level.1
                let id = vertex(p, k == 0 || k == 3 ? n * level.2 : radial, paint)
                if k == 0 { bottom.append(id) }
                if k == 3 { top.append(id) }
            }
            if k > 0 {
                let d = UInt32(steps)
                for i in 0..<steps {
                    let a = start + UInt32(i)
                    let b = start + UInt32((i + 1) % steps)
                    triangle(a - d, b - d, b)
                    triangle(a - d, b, a)
                }
            }
        }
        for i in 1..<(steps - 1) {
            triangle(bottom[0], bottom[i], bottom[i + 1])
            triangle(top[0], top[i], top[i + 1])
        }
    }

    func tug() {
        // A broad stern, fine entry at the bow and a little sheer at both ends.
        func hull(_ a: Float, _ r: Float, _ z: Float) -> P3 {
            let x = cos(a)
            let y = sin(a)
            let rise = x * x * (x > 0 ? Float(0.107) : Float(0.034))
            return P3(x * r, y * r * 0.484 * (1 - 0.22 * x), z + rise * r)
        }
        func strake(_ r0: Float, _ z0: Float, _ r1: Float, _ z1: Float, _ paint: Enamel) {
            grid(48, 1, paint) { u, v in
                let a = u * tau3
                let p = hull(a, r0, z0)
                let q = hull(a, r1, z1)
                let tangent = hull(a + 0.002, 1, 0) - hull(a - 0.002, 1, 0)
                return (v > 0 ? q : p, cross(tangent, q - p))
            }
        }
        strake(0, -0.32, 0.48, -0.32, navy)
        strake(0.48, -0.32, 0.83, -0.16, navy)
        strake(0.83, -0.16, 0.947, 0.035, wine)
        strake(0.947, 0.035, 0.978, 0.077, cream)
        strake(0.978, 0.077, 1, 0.254, Enamel(0xfc2f1d))
        strake(1, 0.254, 1.025, 0.273, ink)
        strake(1.025, 0.273, 1.025, 0.319, navy)
        strake(1.025, 0.319, 1.009, 0.334, teal)
        strake(1.009, 0.334, 0.925, 0.334, scarlet)
        strake(0.925, 0.334, 0.91, 0.309, wine)
        strake(0.91, 0.309, 0.91, 0.259, cedar)
        // Nine cedar planks converge toward the ends of the hull.
        func board(_ left: Float, _ right: Float, _ paint: Enamel) {
            grid(24, 1, paint) { a, b in
                let angle = a * Float.pi
                let edge = hull(angle, 0.91, 0.259)
                let pitch = edge.x * (edge.x > 0 ? Float(-0.235) : -0.074)
                return (P3(edge.x, edge.y * (b > 0 ? right : left), edge.z), P3(pitch, 0, 1))
            }
        }
        for i in 0..<9 {
            let left = 2 * Float(i) / 9 - 1
            let right = 2 * Float(i + 1) / 9 - 1
            board(left, right - 0.022, i % 2 == 0 ? wood : Enamel(0xd28b47, 0))
            board(right - 0.022, right, cedar)
        }
        let post = P3(0.704, 0, 0.314)
        block(post, P3(0.059, 0.114, 0.024), 0.024, navy)
        for sign: Float in [-1, 1] {
            let bitt = post + near3 * (sign * 0.058)
            rod(bitt, bitt + up3 * 0.078, 0.029, bronze)
            rod(bitt + up3 * 0.078, bitt + up3 * 0.098, 0.039, gilt, 14)
        }
        // Bright brass bulwark rail around the raised bow.
        func rail(_ a: Float) -> P3 { hull(a, 0.949, 0.446) }
        for i in 0..<10 {
            let a = Float(i - 5) * 0.19
            rod(rail(a), rail(a + 0.19), 0.013, gilt, 7)
        }
        for i in -2...2 {
            let p = rail(Float(i) * 0.475)
            rod(p - up3 * 0.13, p, 0.013, brass, 8)
            oval(p, P3(repeating: 0.021), gilt, 8, 5)
        }
        block(P3(0.135, 0, 0.419), P3(0.39, 0.296, 0.160), 0.079, cream)
        block(P3(0.135, 0, 0.373), P3(0.40, 0.308, 0.044), 0.065, navy)
        block(P3(0.135, 0, 0.67), P3(0.35, 0.269, 0.192), 0.061, cream)
        block(P3(0.135, 0, 0.798), P3(0.398, 0.319, 0.027), 0.084, navy)
        block(P3(0.135, 0, 0.851), P3(0.41, 0.326, 0.049), 0.092, red)
        block(P3(0.135, 0, 0.888), P3(0.37, 0.287, 0.025), 0.084, scarlet)
        func pane(_ p: P3, _ normal: P3, _ width: Float) {
            block(p, P3(width, 0.104, 0.012), 0.03, navy, axis: normal)
            block(p + normal * 0.011, P3(width - 0.018, 0.082, 0.009), 0.026, Enamel(0x279db1), axis: normal)
            block(
                p + normal * 0.022 + up3 * 0.048, P3(width - 0.039, 0.012, 0.004), 0.009, Enamel(0xb2faf3),
                axis: normal)
        }
        for side: Float in [-1, 1] {
            let out = near3 * side
            pane(P3(0.485, side * 0.108, 0.683), right3, 0.094)
            pane(P3(-0.006, side * 0.269, 0.683), out, 0.126)
            pane(P3(0.267, side * 0.269, 0.683), out, 0.115)
            pane(P3(-0.215, side * 0.104, 0.683), -right3, 0.086)
            let port = P3(0.30, side * 0.296, 0.498)
            rod(port, port + out * 0.013, 0.064, navy, 18)
            ring(port + out * 0.018, out, 0.057, 0.014, brass, 18, 6)
            // Side-mounted rescue rings with four broad red bindings.
            let life = P3(-0.136, side * 0.34, 0.483)
            rod(life + up3 * 0.101 - out * 0.078, life + up3 * 0.101, 0.025, brass)
            for j in 0..<4 {
                let a = Float(j) * tau3 / 4
                ring(life, out, 0.105, 0.036, red, 4, 8, from: a - 0.30, to: a + 0.30)
                ring(life, out, 0.105, 0.036, pearl, 6, 8, from: a + 0.30, to: a + tau3 / 4 - 0.30)
            }
            // Low aft guard rail.
            for i in 0..<7 {
                let a = 1.97 + Float(i) * 0.14
                let p = hull(side * a, 0.959, 0.451)
                let q = hull(side * (a + 0.14), 0.959, 0.451)
                rod(p, q, 0.012, brass, 7)
                if i % 3 == 0 { rod(p - up3 * 0.14, p, 0.013, brass, 7) }
            }
        }
        // Flared enamel funnel, banded in the boat's colors.
        let stack = P3(-0.47, 0, 0.271)
        lathe(stack, up3, 28, [(0, 0), (0.207, 0), (0.204, 0.079), (0.142, 0.129)], navy, smooth: false)
        lathe(stack, up3, 28, [(0.142, 0.12), (0.134, 0.328)], red)
        lathe(stack, up3, 28, [(0.134, 0.328), (0.134, 0.409)], cream)
        lathe(stack, up3, 28, [(0.134, 0.409), (0.139, 0.586)], scarlet)
        lathe(stack, up3, 28, [(0.139, 0.586), (0.141, 0.651)], cream)
        lathe(
            stack, up3, 28, [(0.141, 0.651), (0.165, 0.693), (0.171, 0.761), (0.15, 0.784), (0.118, 0.784)],
            navy)
        lathe(stack, up3, 28, [(0.118, 0.784), (0.118, 0.668), (0, 0.665)], ink, smooth: false)
        ring(stack + up3 * 0.703, up3, 0.162, 0.012, brass, 28, 6)
        // Beacon, coaming and rudder.
        let beacon = P3(0.17, 0, 0.915)
        rod(beacon - up3 * 0.02, beacon + up3 * 0.042, 0.094, navy, 18)
        oval(beacon + up3 * 0.046, P3(0.069, 0.069, 0.088), Enamel(0xffb22a, 3), 16, 8)
        ring(beacon + up3 * 0.047, up3, 0.074, 0.012, gilt, 16, 6)
        let horn = P3(0.208, -0.153, 0.986)
        rod(horn - up3 * 0.083, horn, 0.022, bronze, 12)
        lathe(
            horn, right3, 20,
            [
                (0, -0.083), (0.033, -0.069), (0.031, 0.01),
                (0.04, 0.105), (0.074, 0.159), (0.075, 0.178),
            ], brass)
        lathe(horn, right3, 20, [(0.075, 0.178), (0.043, 0.156), (0, 0.111)], bronze)
        ring(horn + right3 * 0.178, right3, 0.069, 0.011, gilt, 18, 6)
        block(P3(-0.962, 0, -0.119), P3(0.102, 0.038, 0.21), 0.03, navy)
        let mast = P3(-0.783, 0, 0.296)
        rod(mast, mast + up3 * 0.615, 0.019, brass)
        oval(mast + up3 * 0.62, P3(repeating: 0.033), gilt, 10, 6)
        func pennant(_ s: Float, _ t: Float) -> P3 {
            let y = 0.049 * sin(6.7 * s) - 0.099 * t * min(1, 7 * s)
            return mast + P3(-0.312 * s, y, 0.475 + (t - 0.5) * 0.195 * (1 - s * 0.84) + 0.04 * sin(4 * s))
        }
        grid(14, 3, red) { s, t in
            let tangent = pennant(s + 0.01, t) - pennant(s, t)
            return (pennant(s, t), cross(tangent, pennant(s, t + 0.01) - pennant(s, t)))
        }
        oval(pennant(0.25, 0.48), P3(0.045, 0.032, 0.047), cream, 12, 6)
    }

    func duck() {
        // A single plump body, tapering into the swept-up tail.
        func body(_ a: Float, _ b: Float) -> P3 {
            let t = a * tau3
            let h = b * Float.pi
            let x = -cos(h)
            let y = sin(h) * cos(t)
            let z = sin(h) * sin(t)
            let tail = pow(max(-x, 0), 5)
            let width = 0.589 + 0.063 * x
            return P3(-0.135 + 0.832 * x, y * width, 0.116 + 0.463 * z + 0.414 * tail)
        }
        grid(44, 26, lemon) { a, b in
            let c = max(0.001, min(0.999, b))
            let da = body(a + 0.001, c) - body(a - 0.001, c)
            let db = body(a, c + 0.001) - body(a, c - 0.001)
            return (body(a, b), cross(da, db))
        }
        let head = P3(0.286, 0, 0.665)
        oval(head, P3(0.482, 0.469, 0.49), Enamel(0xffd92a), 40, 24)
        // Three nested arcs give the little crest a carved silhouette.
        for i in -1...1 {
            let k = Float(i)
            let p = head + P3(-0.149 + abs(k) * 0.032, 0.105 * k, 0.46 - abs(k) * 0.037)
            oval(p, P3(0.073, 0.083, 0.148), lemon, 16, 9, axis: P3(-0.76, k * 0.32, 0.59))
        }
        for sign: Float in [-1, 1] {
            let side = sign * near3
            // Broad scalloped wing with shallow cut feathers.
            let wing = P3(-0.229, sign * 0.488, 0.222)
            let sweep = P3(1, 0, -0.274)
            oval(wing, P3(0.181, 0.248, 0.462), honey, 24, 14, axis: sweep)
            oval(
                wing + side * 0.014 + up3 * 0.029, P3(0.173, 0.239, 0.457), Enamel(0xffc01a), 24, 14,
                axis: sweep)
            for i in 0...2 {
                let f = Float(i)
                let p = wing + P3(-0.138 + f * 0.047, sign * (0.137 - 0.006 * abs(f - 1)), 0.156 - 0.109 * f)
                oval(
                    p, P3(0.050, 0.063, 0.238 - 0.037 * f), Enamel(0xffd33b), 14, 8,
                    axis: P3(1, 0, -0.37 + 0.08 * f))
            }
            // Face points slightly upwards for the table-top view.
            let outward = normalize(P3(0.645, sign * 0.714, 0.349))
            let eye = head + outward * 0.463
            oval(eye, P3(0.101, 0.113, 0.045), Enamel(0x9b5319), 22, 12, axis: outward)
            oval(eye + outward * 0.014, P3(0.093, 0.104, 0.052), Enamel(0x231624), 24, 14, axis: outward)
            let tangent = normalize(cross(up3, outward))
            let up = normalize(cross(outward, tangent))
            oval(
                eye + outward * 0.064 + up * 0.032 - tangent * 0.021, P3(repeating: 0.029),
                Enamel(0xfffbee, 3), 12, 7)
            oval(eye + outward * 0.061 - up * 0.013 + tangent * 0.038, P3(repeating: 0.011), pearl, 8, 6)
            let cheek = normalize(P3(0.536, sign * 0.826, -0.060))
            oval(head + cheek * 0.468, P3(0.103, 0.073, 0.017), Enamel(0xff8057), 18, 9, axis: cheek)
        }
        // Bill with a dark smile line and two recessed nostrils.
        let lip = P3(0.751, 0, 0.599)
        oval(lip - up3 * 0.058, P3(0.239, 0.187, 0.085), Enamel(0xeb5014), 26, 12)
        oval(lip - up3 * 0.014, P3(0.245, 0.197, 0.051), Enamel(0x9f3917), 26, 11)
        oval(lip + up3 * 0.041, P3(0.247, 0.213, 0.089), Enamel(0xff8621), 30, 14)
        for sign: Float in [-1, 1] {
            oval(lip + P3(0.072, sign * 0.068, 0.121), P3(0.022, 0.012, 0.009), Enamel(0x943b19), 12, 6)
        }
    }

    func ball() {
        let c = P3(0, 0, 0.54)
        let (u, v, w) = axes(P3(0.36, 0.51, 0.82))
        let colors = [red, cream, Enamel(0x1ca6c8), cream, lemon, cream, Enamel(0x34ddad), cream]
        let cap: Float = 0.229
        func skin(_ a: Float, _ b: Float) -> P3 {
            let x = a * tau3 / 8
            let y = cap + b * (Float.pi - 2 * cap)
            return (u * cos(x) + v * sin(x)) * sin(y) + w * cos(y)
        }
        for i in colors.indices {
            grid(12, 30, colors[i]) { a, b in
                let d = skin(Float(i) + a, b)
                let radius = 0.987 + 0.013 * pow(max(0, sin(a * Float.pi)), 0.56)
                let tangent = skin(Float(i) + a + 0.003, b) - d
                let soft = 0.157 * (pow(a, 4) - pow(1 - a, 4))
                return (c + d * radius, d + normalize(tangent) * soft)
            }
        }
        for sign: Float in [-1, 1] {
            let n = w * sign
            let top = c + n * 0.967
            ring(top, n, 0.222, 0.019, cream, 36, 7)
            lathe(
                top, n, 36, [(0.224, -0.012), (0.216, 0.018), (0.179, 0.032), (0.09, 0.044), (0, 0.047)], red)
            ring(top + n * 0.031, n, 0.154, 0.011, pearl, 30, 6)
            oval(top + n * 0.045, P3(0.066, 0.066, 0.02), cream, 16, 8, axis: n)
            oval(top + n * 0.059, P3(0.042, 0.042, 0.015), navy, 16, 7, axis: n)
        }
    }

    func buoy() {
        // Hollow floating base, brass cage and small suspended bell.
        let o = P3.zero
        lathe(o, up3, 40, [(0, -0.32), (0.45, -0.32), (0.688, -0.15), (0.761, 0.11)], wine)
        lathe(o, up3, 40, [(0.761, 0.11), (0.747, 0.198), (0.693, 0.274)], red)
        lathe(o, up3, 40, [(0.693, 0.274), (0.629, 0.329), (0.431, 0.361)], pearl)
        lathe(o, up3, 40, [(0.431, 0.361), (0.342, 0.402), (0, 0.402)], red)
        ring(up3 * 0.129, up3, 0.746, 0.034, brass, 36, 7)
        ring(up3 * 0.369, up3, 0.416, 0.024, gilt, 32, 7)
        for j in 0..<4 {
            let angle = Float(j) * tau3 / 4 + 0.785
            let p = P3(0.396 * cos(angle), 0.396 * sin(angle), 0.332)
            rod(p, p + up3 * 0.871, 0.036, brass, 12)
            rod(p, p + up3 * 0.145, 0.056, navy, 12)
            ring(p + up3 * 0.139, up3, 0.055, 0.013, gilt, 12, 6)
        }
        lathe(
            o, up3, 28,
            [(0.312, 0.593), (0.236, 0.676), (0.185, 0.864), (0.161, 0.997), (0.093, 1.07), (0.068, 1.188)],
            brass)
        ring(up3 * 0.587, up3, 0.281, 0.041, gilt, 28, 8)
        rod(up3 * 0.516, up3 * 0.676, 0.03, bronze, 12)
        oval(up3 * 0.506, P3(repeating: 0.073), bronze, 16, 8)
        ring(up3 * 0.752, up3, 0.21, 0.016, bronze, 24, 6)
        lathe(o, up3, 40, [(0, 1.139), (0.505, 1.139), (0.566, 1.159), (0.566, 1.206)], wine)
        lathe(
            o, up3, 40,
            [(0.566, 1.206), (0.542, 1.319), (0.431, 1.462), (0.271, 1.54), (0.127, 1.574), (0, 1.589)],
            scarlet)
        ring(up3 * 1.207, up3, 0.566, 0.028, cream, 36, 8)
        for j in 0..<7 {
            let a = Float(j) * tau3 / 7
            let spoke = P3(cos(a), sin(a), 0)
            oval(
                up3 * 1.449 + spoke * 0.427, P3(0.107, 0.104, 0.026), pearl, 16, 8,
                axis: spoke * 0.73 + up3 * 0.68)
        }
        rod(up3 * 1.55, up3 * 1.636, 0.143, navy, 24)
        ring(up3 * 1.623, up3, 0.137, 0.022, brass, 24, 7)
        ring(up3 * 1.717, near3, 0.129, 0.038, gilt, 24, 9)
    }

    func star() {
        let x = right3
        let y = normalize(P3(0, 1, -0.401))
        let z = cross(x, y)
        let c = up3 * 0.375
        func ray(_ index: Int) -> P3 {
            let a = Float(index) * tau3 / 10 - Float.pi / 2
            return (cos(a) * x + sin(a) * y) * (index % 2 == 0 ? 1 : 0.506)
        }
        let top = c + z * 0.282
        for i in 0..<10 {
            let a = ray(i)
            let b = ray(i + 1)
            let face = normalize(a + b)
            facet(c + a, c + b, c + b - z * 0.145, face, bronze)
            facet(c + a, c + a - z * 0.145, c + b - z * 0.145, face, bronze)
            facet(c + a - z * 0.145, c + b - z * 0.145, c - z * 0.269, -z, brass)
            let p = c + 0.918 * a + z * 0.055
            let q = c + 0.918 * b + z * 0.055
            facet(c + a, c + b, p, z, gilt)
            facet(c + b, p, q, z, gilt)
            facet(p, q, top, z, i % 2 == 0 ? Enamel(0xffca35, 2) : Enamel(0xf79e18, 2))
        }
        // A raised cabochon in a dark setting, with triangular facets on its crown.
        lathe(c, z, 32, [(0.236, 0.133), (0.253, 0.237), (0.235, 0.293), (0, 0.302)], bronze)
        ring(c + z * 0.272, z, 0.223, 0.037, gilt, 32, 9)
        let gems = [Enamel(0x006d98), Enamel(0x14c9c1), Enamel(0x70f6ef), Enamel(0x0faabc)]
        for i in 0..<10 {
            let a = normalize(ray(i))
            let b = normalize(ray(i + 1))
            let p = c + a * 0.205 + z * 0.286
            let q = c + b * 0.205 + z * 0.286
            let s = c + a * 0.121 + z * 0.40
            let t = c + b * 0.121 + z * 0.40
            facet(p, q, s, z, gems[i % 4])
            facet(q, s, t, z, gems[(i + 1) % 4])
            facet(s, t, c + z * 0.405, z, Enamel(0x68f4de))
        }
    }
}
