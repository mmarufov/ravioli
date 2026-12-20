import MetalKit
import simd

private func target(_ device: MTLDevice, _ width: Int, _ height: Int, _ format: MTLPixelFormat) -> MTLTexture
{
    let d = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: format, width: width, height: height, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]
    d.storageMode = .private
    return device.makeTexture(descriptor: d)!
}

final class Engine {
    let device = MTLCreateSystemDefaultDevice()!
    let queue: MTLCommandQueue
    let water, plant, particle, focus, slope: MTLRenderPipelineState
    let koi: KoiRenderer
    let toyRenderer: ToyRenderer
    var harbor = Harbor()
    var play = Play()
    var hover: Int?
    var playing = true
    var tilt: Float = 0.65, goalTilt: Float = 0.65
    let surfaces: [MTLTexture]
    let maps: [MTLTexture]
    let normals, caustic: MTLTexture
    let grid: MTLBuffer
    var fish: MTLTexture?
    let audio = PondAudio()
    private var slot = 0
    private let permits = DispatchSemaphore(value: 3)
    var pond = Pond()
    var school = School()
    var effects = Garden()
    var center = V.zero, goalCenter = V.zero
    var zoom: Float = 1, goalZoom: Float = 1
    var aspect: Float = 1.6
    var whole: V {
        let ratio = max(0.2, aspect)
        let height = playing ? max(0.98, 1.56 / ratio, min(1, 1.8 / ratio)) : min(1, 1.8 / ratio)
        return V(ratio, 1 / cos(tilt)) * height
    }
    var span: V { whole / zoom }
    func project(_ uv: V) -> V { (uv - 0.5) * span + center }
    func constrain(_ c: V, _ scale: Float) -> V {
        let limit = simd_max(V.zero, V(0.9, 0.5) - whole / (2 * scale))
        return simd_clamp(c, -limit, limit)
    }
    func magnify(_ delta: Float, at uv: V) {
        goalZoom = min(3.5, max(1, goalZoom * exp(delta)))
        goalCenter = constrain(project(uv) - (uv - 0.5) * whole / goalZoom, goalZoom)
    }
    func reset() {
        let best = play.best
        harbor = Harbor()
        play = Play()
        play.best = best
        hover = nil
        pond = Pond()
        school = School()
        effects = Garden()
        goalCenter = .zero
        goalZoom = 1
        listen()
    }
    func soundPosition(_ p: V) -> V {
        (p - center) / span * V(1.6, 1)
    }
    func listen() {
        harbor.onLand = { [weak self] toy in
            guard let self else { return }
            self.play.landed(toy, self.pond)
        }
        pond.onSound = { [weak self] name, p, energy in
            guard let self else { return }
            self.audio.sound(name, self.soundPosition(p), energy)
            self.effects.event(name, p, energy)
        }
    }
    func feed(_ p: V) {
        school.feed(p)
        pond.impulse(p, 0.38)
        audio.sound("drop", soundPosition(p), 0.32)
    }
    init() throws {
        let gpu = device
        queue = gpu.makeCommandQueue()!
        let bundle = Bundle.main
        func library(_ name: String) throws -> MTLLibrary {
            let source = try String(
                contentsOf: bundle.url(forResource: name, withExtension: "metal")!, encoding: .utf8)
            return try gpu.makeLibrary(source: source, options: nil)
        }
        let lib = try library("Water")
        func pipeline(
            _ v: String, _ f: String, _ format: MTLPixelFormat = .bgra8Unorm, _ blend: Bool = false,
            _ sum: Bool = false
        ) throws -> MTLRenderPipelineState {
            let pd = MTLRenderPipelineDescriptor()
            pd.vertexFunction = lib.makeFunction(name: v)
            pd.fragmentFunction = lib.makeFunction(name: f)
            let a = pd.colorAttachments[0]!
            a.pixelFormat = format
            if format == .bgra8Unorm {
                pd.depthAttachmentPixelFormat = .depth32Float
                pd.rasterSampleCount = ToyRenderer.samples
            }
            if blend {
                a.isBlendingEnabled = true
                a.sourceRGBBlendFactor = .one
                a.sourceAlphaBlendFactor = .one
                a.destinationRGBBlendFactor = sum ? .one : .oneMinusSourceAlpha
                a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try gpu.makeRenderPipelineState(descriptor: pd)
        }
        water = try pipeline("vertexScreen", "water")
        slope = try pipeline("vertexScreen", "normals", .rgba16Float)
        focus = try pipeline("ray", "flux", .r16Float, true, true)
        plant = try pipeline("quadSprite", "plant", .bgra8Unorm, true)
        particle = try pipeline("quadSprite", "spark", .bgra8Unorm, true)
        koi = try KoiRenderer(device: gpu, library: library("Koi"))
        toyRenderer = try ToyRenderer(gpu, library("Toys"))
        let td = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r32Float, width: W, height: H, mipmapped: false)
        td.storageMode = .shared
        surfaces = (0..<3).map { _ in gpu.makeTexture(descriptor: td)! }
        normals = target(gpu, W * 2, H * 2, .rgba16Float)
        caustic = target(gpu, W * 2, H * 2, .r16Float)
        var ix = [UInt32]()
        for y in 0..<H {
            for x in 0..<W {
                let k = UInt32(y * (W + 1) + x)
                let m = k + UInt32(W + 1)
                ix += [k, m, k + 1, k + 1, m, m + 1]
            }
        }
        grid = gpu.makeBuffer(bytes: ix, length: 4 * ix.count)!
        let loader = MTKTextureLoader(device: gpu)
        maps = try ["Gravel.jpg", "GravelN.jpg", "Stones.jpg", "StonesN.jpg", "Sky.png", "Botany.png"].map {
            file in
            try loader.newTexture(
                URL: bundle.resourceURL!.appendingPathComponent("Art/" + file),
                options: [
                    .SRGB: false, .generateMipmaps: true, .origin: MTKTextureLoader.Origin.topLeft.rawValue,
                ])
        }
        listen()
    }

    func step() {
        tilt += (goalTilt - tilt) * 0.071
        if abs(goalTilt - tilt) < 0.0001 { tilt = goalTilt }
        zoom = 1 / (0.87 / zoom + 0.13 / goalZoom)
        goalCenter = constrain(goalCenter, goalZoom)
        center = constrain(center + (goalCenter - center) * 0.13, zoom)
        pond.step()
        if playing && play.mode != .echo { harbor.step(pond) }
        school.step(pond)
        effects.step(pond, school, span.y)
        if playing { play.step(pond, harbor, effects) }
        audio.setWeather(pond.rain, pond.dusk)
    }
    func encode(_ destination: MTLRenderPassDescriptor) -> MTLCommandBuffer {
        let pass = destination.copy() as! MTLRenderPassDescriptor
        permits.wait()
        let cmd = queue.makeCommandBuffer()!
        cmd.addCompletedHandler { [permits] _ in permits.signal() }
        let dst = pass.colorAttachments[0].texture!
        if fish?.width != dst.width || fish?.height != dst.height {
            fish = target(device, dst.width, dst.height, .bgra8Unorm)
        }
        let surface = surfaces[slot]
        slot = (slot + 1) % surfaces.count
        surface.replace(
            region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: pond.field, bytesPerRow: W * 4)
        var u = [
            Q(span.x, span.y, center.x, center.y), Q(pond.t, pond.rain, pond.dusk, Float(pond.bodies.count)),
            Q(Float(W), Float(H), Float(dst.width), Float(dst.height)),
        ]
        let lamps = pond.bodies.filter { $0.kind == 5 }
        u.append(Q(Float(lamps.count), tilt, playing ? 1 : 0, 0))
        for b in lamps { u.append(Q(b.p.x, b.p.y, b.angle, b.lift)) }
        func render(_ tex: MTLTexture, _ p: MTLRenderPipelineState) -> MTLRenderCommandEncoder {
            let d = MTLRenderPassDescriptor()
            let a = d.colorAttachments[0]!
            a.texture = tex
            a.loadAction = .clear
            a.storeAction = .store
            let e = cmd.makeRenderCommandEncoder(descriptor: d)!
            e.setRenderPipelineState(p)
            e.setFragmentBytes(u, length: u.count * 16, index: 0)
            e.setVertexBytes(u, length: u.count * 16, index: 0)
            return e
        }
        let n = render(normals, slope)
        n.setFragmentTexture(surface, index: 0)
        n.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        n.endEncoding()
        let c = render(caustic, focus)
        c.setVertexTexture(normals, index: 0)
        c.drawIndexedPrimitives(
            type: .triangle, indexCount: grid.length / 4, indexType: .uint32, indexBuffer: grid,
            indexBufferOffset: 0)
        c.endEncoding()
        koi.encode(cmd, target: fish!, span: span, center: center, school: school)

        toyRenderer.prepare(cmd, pass, self, normals)
        let enc = cmd.makeRenderCommandEncoder(descriptor: pass)!
        enc.setRenderPipelineState(water)
        enc.setFragmentBytes(u, length: u.count * 16, index: 0)
        enc.setVertexBytes(u, length: u.count * 16, index: 0)
        for (j, tex) in ([normals, caustic, fish!] + maps).enumerated() {
            enc.setFragmentTexture(tex, index: j)
        }
        enc.setFragmentTexture(toyRenderer.reflection, index: 9)
        enc.setFragmentTexture(toyRenderer.shadowMap, index: 10)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        func draw(_ data: [Q], _ state: MTLRenderPipelineState) {
            guard data.count > 0 else { return }
            enc.setRenderPipelineState(state)
            for pos in stride(from: 0, to: data.count, by: 240) {
                let count = min(240, data.count - pos)
                data.withUnsafeBufferPointer { buf in
                    enc.setVertexBytes(buf.baseAddress! + pos, length: count * 16, index: 1)
                }
                enc.drawPrimitives(
                    type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count / 2)
            }
        }
        var objects = [Q]()
        for i in pond.bodies.indices.sorted(by: { pond.bodies[$0].lift < pond.bodies[$1].lift }) {
            let b = pond.bodies[i]
            let tile = [i % 3, 4 + i % 2, 6, 3, 7, 8][b.kind]
            objects.append(Q(b.p.x, b.p.y, b.r * 2.65, b.angle))
            objects.append(Q(Float(tile), b.lift, Float(i), Float(b.kind)))
        }
        draw(objects, plant)
        draw(effects.instances(pond, school), particle)
        if playing {
            draw(play.marks(pond, harbor, tilt, above: false), particle)
            toyRenderer.draw(enc)
            enc.setVertexBytes(u, length: u.count * 16, index: 0)
            draw(play.marks(pond, harbor, tilt, above: true), particle)
        }
        enc.endEncoding()
        return cmd
    }
}
