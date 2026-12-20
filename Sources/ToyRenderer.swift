import MetalKit
import simd

private struct Batch {
    let vertices, indices: MTLBuffer
    init(_ mesh: ToyMesh, _ device: MTLDevice) {
        vertices = device.makeBuffer(
            bytes: mesh.vertices, length: mesh.vertices.count * MemoryLayout<ToyVertex>.stride)!
        indices = device.makeBuffer(bytes: mesh.indices, length: mesh.indices.count * 4)!
    }
    func render(_ encoder: MTLRenderCommandEncoder, _ instances: [Q]) {
        guard !instances.isEmpty else { return }
        encoder.setVertexBuffer(vertices, offset: 0, index: 0)
        encoder.setVertexBytes(instances, length: 16 * instances.count, index: 1)
        encoder.drawIndexedPrimitives(
            type: .triangle, indexCount: indices.length / 4, indexType: .uint32, indexBuffer: indices,
            indexBufferOffset: 0, instanceCount: instances.count / 3)
    }
}

final class ToyRenderer {
    private let meshes: [Batch]
    private let paint, mirror, shadow: MTLRenderPipelineState
    private let depthTest: MTLDepthStencilState
    private let device: MTLDevice
    let shadowMap: MTLTexture
    private var mirrorDepth: MTLTexture!
    private(set) var reflection: MTLTexture!
    private var depth: MTLTexture!
    private var multisample: MTLTexture!
    static let samples = 4
    private var poses = [[Q]](repeating: [], count: 7)
    private var camera = [Q]()
    private var slopes: MTLTexture!

    private static func attachment(
        _ d: MTLDevice, _ w: Int, _ h: Int, color: Bool = false, sampled: Bool = false, samples: Int = 1
    ) -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: color ? .bgra8Unorm : .depth32Float, width: w, height: h, mipmapped: false)
        if samples > 1 {
            desc.textureType = .type2DMultisample
            desc.sampleCount = samples
        }
        desc.usage = sampled ? [.renderTarget, .shaderRead] : .renderTarget
        desc.storageMode = sampled ? .private : .memoryless
        return d.makeTexture(descriptor: desc)!
    }
    init(_ d: MTLDevice, _ lib: MTLLibrary) throws {
        device = d
        let models = (0...4).map(ToyModels.make) + [Scenery.lifering(), Scenery.shore()]
        meshes = models.map { Batch($0, d) }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = lib.makeFunction(name: "occluder")
        desc.depthAttachmentPixelFormat = .depth32Float
        shadow = try d.makeRenderPipelineState(descriptor: desc)
        desc.vertexFunction = lib.makeFunction(name: "objectVertex")
        desc.fragmentFunction = lib.makeFunction(name: "objectColor")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        mirror = try d.makeRenderPipelineState(descriptor: desc)
        desc.rasterSampleCount = Self.samples
        paint = try d.makeRenderPipelineState(descriptor: desc)
        let z = MTLDepthStencilDescriptor()
        z.depthCompareFunction = .less
        z.isDepthWriteEnabled = true
        depthTest = d.makeDepthStencilState(descriptor: z)!
        shadowMap = Self.attachment(d, 1536, 1152, sampled: true)
    }
    func prepare(
        _ cmd: MTLCommandBuffer, _ pass: MTLRenderPassDescriptor, _ engine: Engine, _ normals: MTLTexture
    ) {
        let w = pass.colorAttachments[0].texture!.width
        let h = pass.colorAttachments[0].texture!.height
        if depth?.width != w || depth?.height != h {
            depth = Self.attachment(device, w, h, samples: Self.samples)
            multisample = Self.attachment(device, w, h, color: true, samples: Self.samples)
            mirrorDepth = Self.attachment(device, max(1, w / 2), max(1, h / 2))
            reflection = Self.attachment(device, max(1, w / 2), max(1, h / 2), color: true, sampled: true)
        }
        slopes = normals
        let pond = engine.pond
        camera = [
            Q(engine.span.x, engine.span.y, engine.center.x, engine.center.y),
            Q(engine.tilt, pond.rain, pond.dusk, pond.t),
        ]
        for i in poses.indices { poses[i].removeAll(keepingCapacity: true) }
        if engine.playing {
            for toy in engine.play.visibleToys(engine.harbor) {
                let hovered: Float = engine.hover == toy.id || engine.harbor.held == toy.id ? 1 : 0
                let burst = engine.play.flash[toy.id] ?? 0
                poses[toy.kind] += [
                    Q(toy.p.x, toy.p.y, toy.z, toy.r),
                    Q(toy.yaw, toy.pitch, toy.roll, Float(toy.kind)),
                    Q(
                        hovered, burst, toy.paddle,
                        toy.id < 0 ? Float(-toy.id - 1) * 0.209 : Float(max(0, toy.id - 3) % 7) / 7),
                ]
            }
            if let p = engine.play.target {
                let t = pond.t
                if engine.play.mode == .stars {
                    poses[4] += [
                        Q(p.x, p.y, 0.065 + 0.009 * sin(3 * t), 0.053),
                        Q(0.26 * sin(t * 2), 0.16 * sin(2.1 * t), -0.42, 4), Q(0, 0.12, 0, 0),
                    ]
                } else {
                    poses[5] += [
                        Q(p.x, p.y, 0.009, 0.129), Q(t * 0.21, 0.035 * sin(4 * t), 0.04 * cos(4 * t), 5),
                        .zero,
                    ]
                }
            }
            poses[6] += [Q(0, 0, 0, 1), Q(0, 0, 0, 6), .zero]
        }
        let d = MTLRenderPassDescriptor()
        d.depthAttachment.texture = shadowMap
        d.depthAttachment.loadAction = .clear
        d.depthAttachment.storeAction = .store
        d.depthAttachment.clearDepth = 1
        let e = cmd.makeRenderCommandEncoder(descriptor: d)!
        e.label = "Sun shadow"
        e.setRenderPipelineState(shadow)
        e.setDepthStencilState(depthTest)
        for i in meshes.indices { meshes[i].render(e, poses[i]) }
        e.endEncoding()
        d.colorAttachments[0].texture = reflection
        d.colorAttachments[0].loadAction = .clear
        d.colorAttachments[0].storeAction = .store
        d.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        d.depthAttachment.texture = mirrorDepth
        d.depthAttachment.storeAction = .dontCare
        let reflected = cmd.makeRenderCommandEncoder(descriptor: d)!
        reflected.label = "Mirrored toys"
        draw(reflected, side: -1)
        reflected.endEncoding()
        let main = pass.colorAttachments[0]!
        main.resolveTexture = main.texture
        main.texture = multisample
        main.storeAction = .multisampleResolve
        main.loadAction = .dontCare
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
    }
    func draw(_ enc: MTLRenderCommandEncoder, side: Float = 1) {
        enc.setRenderPipelineState(side < 0 ? mirror : paint)
        enc.setDepthStencilState(depthTest)
        var orientation = side
        enc.setVertexBytes(camera, length: 32, index: 2)
        enc.setFragmentBytes(camera, length: 32, index: 2)
        enc.setVertexBytes(&orientation, length: 4, index: 3)
        enc.setFragmentBytes(&orientation, length: 4, index: 3)
        enc.setFragmentTexture(shadowMap, index: 10)
        enc.setFragmentTexture(slopes, index: 0)
        for i in meshes.indices { meshes[i].render(enc, poses[i]) }
        enc.setDepthStencilState(nil)
    }
}
