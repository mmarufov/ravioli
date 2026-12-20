import Foundation
import Metal
import simd

private let tank = V(0.90, 0.50)
private let dtKoi: Float = 1 / 120
private func heading(_ a: Float) -> V { V(cos(a), sin(a)) }
private func limit(_ v: V, _ maximum: Float) -> V { v * (maximum / max(maximum, length(v))) }

struct Koi {
    let pattern: Int
    let size: Float
    var nose: V
    var yaw: Float
    var phase: Float
    var depth: Float
    var speed: Float = 0.068
    var turn: Float = 0
    var bend: Float = 0
    var alarm: Float = 0
    var bite: Float = 0
    var wakeClock: Float = 0
    var direction: V { heading(yaw) }
    var middle: V { nose - direction * (size * 0.32) }

    init(_ index: Int, _ length: Float, _ x: Float, _ y: Float, _ angle: Float, _ z: Float, _ curve: Float) {
        pattern = index
        size = length
        nose = V(x, y)
        yaw = angle
        phase = 1.12 + Float(index) * 1.65
        depth = z
        turn = curve
        bend = curve
    }

    // Integrate tangent angles along fixed length vertebrae. A delayed turn
    // travels aft while tail beats continue through the bend.
    func spine() -> [Q] {
        var points = [Q]()
        points.reserveCapacity(33)
        var p = nose
        var previous = direction
        for j in 0...32 {
            let s = Float(j) / 32
            let amplitude = (0.02 + s * s * 0.70) * (0.53 + min(0.68, speed * 3.8))
            let beat = amplitude * sin(phase - 7.1 * s)
            let turnLag = min(1.95, max(-1.95, bend * size / max(0.13, speed) * 0.65))
            let tangent = heading(yaw - turnLag * s + beat)
            if j > 0 { p -= normalize(tangent + previous) * (size / 32) }
            points.append(Q(p.x, p.y, tangent.x, tangent.y))
            previous = tangent
        }
        return points
    }
}

final class School {
    private(set) var fish = [
        Koi(0, 0.311, -0.073, -0.078, 0.84, 0.13, 0.31),
        Koi(1, 0.262, 0.100, 0.173, -2.68, 0.21, -0.53),
        Koi(2, 0.216, 0.354, -0.175, 2.61, 0.29, -0.61),
        Koi(3, 0.186, -0.326, 0.238, -0.37, 0.47, 0.31),
        Koi(4, 0.246, 0.099, -0.222, 2.11, 0.50, 0.47),
    ]
    private(set) var food = [V]()
    private var age = [Float]()
    private var serial = 0
    private var wasDown = false
    private var lastTouch = V.zero

    func feed(_ p: V) {
        let edge = tank - 0.055
        for i in 0..<4 {
            if food.count >= 24 {
                food.removeFirst()
                age.removeFirst()
            }
            let scatter = heading(Float(serial % 257) * 2.39996) * (0.007 + 0.011 * Float(i))
            food.append(simd_clamp(p + scatter, -edge, edge))
            age.append(0)
            serial += 1
        }
    }

    func step(_ pond: Pond) {
        let dt = dtKoi
        let moving = pond.down && wasDown && distance(pond.pointer, lastTouch) > 0.007
        wasDown = pond.down
        lastTouch = pond.pointer
        let edge = tank - 0.04
        for i in food.indices.reversed() {
            age[i] += dt
            let current = limit(pond.current(food[i]), 0.13)
            food[i] = simd_clamp(food[i] + dt * (current * 0.58 + V(0.002, 0.0008)), -edge, edge)
            if age[i] > 21 {
                food.remove(at: i)
                age.remove(at: i)
            }
        }

        // Auction grains by approach time. Each grain and each mouth take
        // part once, so the last grain doesn't pull five noses into a pile.
        var choices = [(cost: Float, swimmer: Int, grain: Int)]()
        for i in fish.indices where fish[i].alarm < 0.26 && fish[i].bite < 0.36 {
            for j in food.indices {
                let delta = food[j] - fish[i].nose
                let d = length(delta)
                let turn = 1 - dot(fish[i].direction, delta) / max(d, 0.001)
                choices.append((d + 0.095 * turn, i, j))
            }
        }
        var assignment = [Int](repeating: -1, count: fish.count)
        var busy = Set<Int>()
        for offer in choices.sorted(by: { $0.cost < $1.cost }) where assignment[offer.swimmer] < 0 {
            if busy.insert(offer.grain).inserted { assignment[offer.swimmer] = offer.grain }
        }
        var consumed = [Int]()
        for i in fish.indices {
            var f = fish[i]
            let forward = f.direction
            let seed = Float(i) * 2.405
            let t = pond.t
            let sway = sin(t * 0.73 + seed) + 0.51 * cos(t * 1.46 - seed)
            let rest = 0.5 + 0.5 * sin(1.23 * t + seed)
            var preferred = heading(f.yaw + 0.58 * sway)
            var speed: Float = 0.042 + 0.057 * rest
            var depth: Float = 0.19 + 0.058 * Float(i) + 0.113 * sin(t * 0.82 + seed)
            var repel = V.zero
            var displacement = V.zero
            var group = V.zero
            for j in fish.indices where i != j {
                let other = fish[j]
                let otherAxis = other.direction
                let tailward = dot(other.nose - f.nose, otherAxis)
                let nearest = other.nose - otherAxis * min(0.58 * other.size, max(0, tailward))
                let away = f.nose - nearest
                let r = max(0.001, length(away))
                let reach = (f.size + other.size) * 0.292
                repel += away / r * max(0, 1 - r / reach)
                if r < 0.38 { group += (otherAxis * 0.13 - away * 0.41) }
                // Keep parallel swimmers apart even when all noses turn
                // toward a pellet. Crossing fish can pass at different depths.
                let separation = f.middle - other.middle
                let apart = max(0.001, length(separation))
                let sameLayer = max(0, 1 - abs(f.depth - other.depth) * 2.5)
                let overlap = max(0, 0.58 * reach - apart)
                displacement += separation / apart * overlap * (3.4 * sameLayer)
            }
            preferred += group - f.nose * 0.75

            let target: Int? = assignment[i] < 0 ? nil : assignment[i]
            let distanceToFood = target.map { distance(f.nose, food[$0]) } ?? 2
            if !food.isEmpty && target == nil { depth += 0.16 }
            if moving && min(distance(f.nose, pond.pointer), distance(f.middle, pond.pointer)) < 0.105 {
                f.alarm = 1
            }
            f.alarm *= 0.977
            f.bite = max(0, f.bite - dt * 2.5)
            let feeding = target != nil && f.alarm < 0.26 && f.bite < 0.36
            if let k = target, feeding {
                let delta = food[k] - f.nose
                preferred = delta / max(distanceToFood, 0.001)
                speed = min(0.221, distanceToFood * 1.58 + 0.012)
                depth = min(depth, max(0.025, distanceToFood * 0.79))
                if distanceToFood < 0.019 && f.depth < 0.18 {
                    let p = food[k]
                    consumed.append(k)
                    f.bite = 1
                    pond.impulse(p, 0.38)
                    pond.onSound?("eat", p, 0.36)
                }
            }
            if f.alarm > 0.05 {
                let away = f.middle - pond.pointer
                preferred += away / max(0.01, length(away)) * (f.alarm * 3.8)
                depth += f.alarm * 0.64
                speed += f.alarm * 0.25
            }
            let drift = limit(pond.current(f.middle), 0.19)
            preferred += repel * (feeding ? min(distanceToFood * 6, 1.2) : 3.1) + drift * 0.61
            let nearFood = feeding && distanceToFood < 0.19
            let margin: Float = nearFood ? 0.025 : 0.18
            let future = f.nose + forward * (nearFood ? 0.006 : 0.076)
            let backup = simd_clamp(future, -tank + margin, tank - margin) - future
            preferred += backup * 13
            let discrepancy = atan2(
                forward.x * preferred.y - forward.y * preferred.x, dot(forward, preferred))
            let rate: Float = (feeding ? 3.05 : 1.61) + f.alarm * 1.65
            f.turn += (min(rate, max(-rate, discrepancy * 3.6)) - f.turn) * (feeding ? 0.105 : 0.055)
            f.bend += (f.turn - f.bend) * 0.044
            f.yaw += f.turn * dt
            if abs(f.yaw) > 6.284 { f.yaw.formTruncatingRemainder(dividingBy: 2 * Float.pi) }
            speed *= max(0.14, min(1, cos(discrepancy) + 0.31))
            if f.bite > 0.3 { speed *= 0.19 }
            f.speed += (speed - f.speed) * (feeding || f.alarm > 0.15 ? 0.057 : 0.022)
            f.phase += dt * (2.3 + 38 * f.speed + abs(f.turn) * 0.74)
            if f.phase > 2 * .pi { f.phase -= 2 * .pi }
            f.depth += (min(1, depth) - f.depth) * (feeding ? 0.035 : 0.012)
            let crowding = limit(displacement, feeding ? 0.029 : 0.071)
            f.nose += dt * (f.direction * f.speed + drift * (0.19 - f.depth * 0.11) + crowding)
            f.nose = simd_clamp(f.nose, -tank + 0.016, tank - 0.016)
            f.wakeClock += dt
            if f.depth < 0.14 && f.wakeClock > 0.15 && f.speed > 0.04 {
                pond.impulse(f.nose, 0.061 + 0.17 * f.speed)
                f.wakeClock = 0
            }
            fish[i] = f
        }
        for k in consumed.sorted(by: >) {
            food.remove(at: k)
            age.remove(at: k)
        }
    }
}

final class KoiRenderer {
    private let pipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let vertices: MTLBuffer
    private let indices: MTLBuffer
    private let count: Int
    private var depth: MTLTexture?

    init(device: MTLDevice, library: MTLLibrary) throws {
        let pd = MTLRenderPipelineDescriptor()
        pd.vertexFunction = library.makeFunction(name: "koiVertex")
        pd.fragmentFunction = library.makeFunction(name: "koiColor")
        pd.depthAttachmentPixelFormat = .depth32Float
        let color = pd.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: pd)
        let ds = MTLDepthStencilDescriptor()
        ds.isDepthWriteEnabled = true
        ds.depthCompareFunction = .lessEqual
        depthState = device.makeDepthStencilState(descriptor: ds)!

        // One indexed mesh. Parts are identified by the third parameter.
        var uv = [Q]()
        var tri = [UInt16]()
        func patch(_ part: Int, _ x: Int, _ y: Int, _ side: Int = 0) {
            let start = uv.count
            for j in 0...y {
                for i in 0...x {
                    uv.append(Q(Float(i) / Float(x), Float(j) / Float(y), Float(part), Float(side)))
                    if j < y && i < x {
                        let a = UInt16(start + j * (x + 1) + i)
                        let b = a + UInt16(x + 1)
                        tri.append(contentsOf: [a, b, a + 1, a + 1, b, b + 1])
                    }
                }
            }
        }
        patch(0, 52, 32)
        patch(1, 14, 22)
        for side in [-1, 1] {
            patch(2, 9, 16, side)
            patch(3, 7, 12, side)
            patch(5, 12, 8, side)
            patch(6, 8, 2, side)
        }
        patch(4, 8, 22)
        count = tri.count
        vertices = device.makeBuffer(bytes: uv, length: uv.count * 16, options: .storageModeShared)!
        indices = device.makeBuffer(bytes: tri, length: tri.count * 2, options: .storageModeShared)!
    }

    func encode(_ cmd: MTLCommandBuffer, target: MTLTexture, span: V, center: V, school: School) {
        if depth?.width != target.width || depth?.height != target.height {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .depth32Float,
                width: target.width, height: target.height, mipmapped: false)
            desc.storageMode = .memoryless
            desc.usage = .renderTarget
            depth = target.device.makeTexture(descriptor: desc)
        }
        let pass = MTLRenderPassDescriptor()
        pass.depthAttachment.texture = depth
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        let color = pass.colorAttachments[0]!
        color.texture = target
        color.clearColor = MTLClearColorMake(0, 0, 0, 0)
        color.loadAction = .clear
        color.storeAction = .store
        let enc = cmd.makeRenderCommandEncoder(descriptor: pass)!
        enc.setRenderPipelineState(pipeline)
        enc.setDepthStencilState(depthState)
        enc.setVertexBuffer(vertices, offset: 0, index: 0)
        var params = [Q]()
        for f in school.fish.sorted(by: { $0.depth > $1.depth }) {
            params.append(Q(f.size, f.phase, f.depth, Float(f.pattern)))
            params.append(Q(f.bite, f.bend, f.speed, 0))
            params.append(contentsOf: f.spine())
        }
        enc.setVertexBytes(params, length: params.count * 16, index: 1)
        var view = Q(span.x, span.y, center.x, center.y)
        enc.setVertexBytes(&view, length: 16, index: 2)
        enc.drawIndexedPrimitives(
            type: .triangle, indexCount: count, indexType: .uint16,
            indexBuffer: indices, indexBufferOffset: 0, instanceCount: school.fish.count)
        enc.endEncoding()
    }
}
