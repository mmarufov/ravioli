import Foundation
import simd

/// Authored banks support the low camera. The playable water stays clear in the middle.
enum Scenery {
    typealias P = SIMD3<Float>
    private static func patch(
        _ mesh: inout ToyMesh, _ w: Int, _ h: Int, _ sample: (Float, Float) -> ToyVertex
    ) {
        let first = mesh.vertices.count
        for j in 0...h {
            for i in 0...w {
                let k = UInt32(mesh.vertices.count)
                let stride = UInt32(w + 1)
                mesh.vertices.append(sample(Float(i) / Float(w), Float(j) / Float(h)))
                if i > 0 && j > 0 {
                    mesh.indices += [k - stride - 1, k - stride, k, k, k - 1, k - stride - 1]
                }
            }
        }
        assert(mesh.vertices.count - first == (w + 1) * (h + 1))
    }
    static func lifering() -> ToyMesh {
        var mesh = ToyMesh()
        for i in 0..<12 {
            patch(&mesh, 8, 18) { u, v in
                let a = (Float(i) + u) * Float.pi / 6
                let b = v * 2 * Float.pi
                let spoke = P(cos(a), sin(a), 0)
                let N = spoke * cos(b) + P(0, 0, sin(b))
                return ToyVertex(
                    position: spoke * 0.85 + N * 0.145, normal: N,
                    color: i % 3 == 0 ? P(1, 0.97, 0.78) : P(1, 0.255, 0.08), material: 1)
            }
        }
        return mesh
    }
    static func shore() -> ToyMesh {
        var mesh = ToyMesh()
        var rng = RNG(state: 73613)
        func random() -> Float { rng.unit() }
        func cobble(_ p: P, _ r: P, _ color: P, _ detail: Int, moss: Bool = true) {
            let offset = 3 * random()
            patch(&mesh, detail * 2, detail) { u, v in
                let a = 2 * Float.pi * u
                let b = Float.pi * (v * 0.68 - 0.18)
                let d = P(cos(a) * cos(b), sin(a) * cos(b), sin(b))
                let k = 1 + 0.066 * sin(3 * a + offset) * cos(b) + 0.048 * cos(5 * b + offset)
                let lichen: Float = moss ? min(1, max(0, (d.z + 0.19 * cos(3 * a) - 0.45) * 2.6)) : 0
                let paint = color + (P(0.30 + color.x * 0.24, 0.402 + color.y * 0.12, 0.185) - color) * lichen
                return ToyVertex(
                    position: p + d * r * k, normal: normalize(d / r), color: paint,
                    material: moss ? 0.22 : 0.38)
            }
        }
        func reed(_ p: P, _ len: Float, _ dir: Float, _ hue: Float) {
            let tangent = P(cos(dir), sin(dir), 0)
            let side = P(-sin(dir), cos(dir), 0)
            let width: Float = 0.003 + random() * 0.005
            let lean: Float = random() + 0.39
            patch(&mesh, 2, 6) { u, v in
                let tip = p + tangent * (v * v * len * lean) + P(0, 0, v * len * (1 - 0.38 * v))
                let leaf =
                    tip + side * ((2 * u - 1) * width * (1 - v * v))
                    + P(0, 0, sin(Float.pi * u) * width * 0.33 * (1 - v))
                let normal = normalize(P(0, 0, 0.45 + v) - tangent * 0.5 + side * (u - 0.5))
                let color = P(0.05, 0.21, 0.12) + P(0.31 * hue, 0.27 + 0.12 * hue, 0.09) * v
                return ToyVertex(position: leaf, normal: normal, color: color, material: 0)
            }
        }
        for sign: Float in [-1, 1] {
            for j in 0..<26 {
                let x = (Float(j) - 12.5) * 0.073
                let y = sign * (0.617 + 0.053 * sin(7 * x + sign) + 0.055 * random())
                let r = 0.052 + 0.059 * random()
                let c: Float = random() * 0.11 + 0.14
                cobble(P(x, y, -0.01), P(r, r * 0.87, r * 0.80), P(c, c + 0.04, c + 0.03), 9)
            }
        }
        let groups: [V] = [
            V(-0.75, -0.52), V(-0.62, -0.55), V(-0.31, -0.55), V(0.595, -0.542), V(0.76, -0.52),
            V(-0.73, 0.54), V(-0.57, 0.55), V(0.36, 0.58), V(0.77, 0.54), V(0.68, 0.54),
        ]
        for spot in groups {
            let p = P(spot.x, spot.y, 0)
            for _ in 0..<10 {
                let c = 0.17 + random() * 0.28
                let r = 0.022 + random() * 0.045
                let q = p + P(random() * 0.18 - 0.09, random() * 0.082 - 0.041, -0.002)
                cobble(q, P(1.26, 1, 0.77) * r, P(c, c + 0.042, c + 0.04), 6, moss: random() > 0.4)
            }
            for _ in 0..<3 {
                let origin = p + P(random() * 0.16 - 0.08, random() * 0.06 - 0.03, 0.018)
                for k in 0..<18 {
                    let a = 2.4 * Float(k)
                    reed(origin, random() * 0.102 + 0.047, a, random())
                }
            }
        }
        // Denser, darker plantings beyond the near stones fill the banks
        // in the low-angle view without covering the water in free play.
        for sign: Float in [-1, 1] {
            for i in 0..<30 {
                let p = P((Float(i) - 14.5) * 0.068, sign * (0.767 + 0.041 * random()), -0.017)
                let c = 0.11 + random() * 0.12
                cobble(p, P(0.095, 0.146, 0.085), P(c, c + 0.045, c + 0.012), 7, moss: false)
                if i % 3 == 1 {
                    for j in 0..<14 {
                        reed(p + P(0, 0, 0.046), 0.115 + 0.112 * random(), 2.4 * Float(j), random())
                    }
                }
            }
        }
        return mesh
    }
}
