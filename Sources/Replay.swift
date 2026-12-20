import MetalKit

// Offscreen video has no NSWindow. Draw the same AppKit controls as
// the window, caching the transparent layer while the score is unchanged.
private final class ReplayHUD {
    let view: Guide
    private var layer: CGImage?
    private var last = ""
    init(_ width: Int, _ height: Int) {
        _ = NSApplication.shared
        view = Guide(frame: NSRect(x: 0, y: 0, width: width, height: height))
        view.appearance = NSAppearance(named: .darkAqua)
        view.animated = false
    }
    func composite(_ e: Engine, _ bytes: inout [UInt8]) {
        let key =
            "\(e.play.mode) \(e.play.status) \(e.play.feedback) \(Int(e.harbor.fuel*42)) \(e.harbor.boosting)"
        let bounds = view.bounds
        if last != key {
            view.update(e, cursor: NSPoint(x: -20, y: -20), visible: false, tip: "", selected: "")
            view.layoutSubtreeIfNeeded()
            if let image = view.bitmapImageRepForCachingDisplay(in: bounds) {
                view.cacheDisplay(in: bounds, to: image)
                layer = image.cgImage
            }
            last = key
        }
        guard let layer else { return }
        let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        bytes.withUnsafeMutableBytes { raw in
            let ctx = CGContext(
                data: raw.baseAddress, width: Int(bounds.width), height: Int(bounds.height),
                bitsPerComponent: 8,
                bytesPerRow: Int(bounds.width) * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format)!
            ctx.draw(layer, in: bounds)
        }
    }
}

extension Engine {
    func play(_ frame: Int) {
        let f = Float(frame)
        switch frame {
        case 24: pond.press(V(-0.22, 0.11))
        case 25..<84:
            let x = (f - 24) / 60
            pond.drag(V(-0.22 + 0.49 * x, 0.11 - 0.21 * sin(x * 3.14)))
        case 84: pond.release()
        case 125: pond.press(V(0.18, 0))
        case 126..<255:
            let a = (f - 125) * 0.083
            pond.drag(V(cos(a) * 0.18, sin(a) * 0.18))
        case 255: pond.release()
        case 300: pond.rainTarget = 1
        case 420: pond.duskTarget = 1
        case 540: pond.rainTarget = 0
        default: break
        }
    }
    func replay(_ folder: String, _ mode: String, _ frames: Int) throws {
        let out = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let width = 1440
        let height = 900
        aspect = Float(width) / Float(height)
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.storageMode = .shared
        d.usage = [.renderTarget, .shaderRead]
        let target = device.makeTexture(descriptor: d)!
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        var rows = "frame,cpu_ms,gpu_ms,wall_ms,leaf_x,leaf_y,leaf_speed,peak_height\n"
        let stills = [
            42, 104, 160, 198, 275, 343, 454, 589, 661, 737, 810, 860, 1014, 1093, 1185, 1248, 1299, 1373,
            1466, 1538, 1653, 1750, 1795, 1880, 1935, 2069, 2125, 2170, 2215, 2300, 2399,
            601, 755, 825, 960, 981, 1128, 1261, 1439, 0, 23, 32, 64, 83, 90, 112, 135, 171, 224, 259, 299,
            315, 375, 419, 435, 510, 570, 599,
        ]
        var samples = Data()
        let record = ["film", "demo", "harbor", "match-film"].contains(mode)
        let tour = HarborTour()
        let hud = mode == "harbor" ? ReplayHUD(width, height) : nil
        if mode == "low" {
            tilt = 0.91
            goalTilt = tilt
        }
        if mode == "match" || mode == "match-film" {
            tilt = 0
            goalTilt = 0
        }
        for frame in 0..<frames {
            try autoreleasepool {
                let start = CACurrentMediaTime()
                if mode == "harbor" || mode == "preview" {
                    tour.run(frame, self)
                } else if mode == "demo" || mode == "tour" {
                    showcase(frame)
                } else {
                    play(frame)
                }
                step()
                step()
                let cmd = encode(pass)
                cmd.commit()
                let cpu = CACurrentMediaTime() - start
                cmd.waitUntilCompleted()
                let dt = CACurrentMediaTime() - start
                if let issue = cmd.error { throw issue }
                if record { samples.append(audio.offlineFrame()) }
                let b = pond.bodies[3]
                let peak = max(abs(pond.field.min()!), abs(pond.field.max()!))
                rows +=
                    "\(frame),\(cpu*1000),\((cmd.gpuEndTime-cmd.gpuStartTime)*1000),\(dt*1000),\(b.p.x),\(b.p.y),\(length(b.v)),\(peak)\n"
                if record || (mode != "bench" && stills.contains(frame)) {
                    var bytes = [UInt8](repeating: 0, count: width * height * 4)
                    target.getBytes(
                        &bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height),
                        mipmapLevel: 0)
                    hud?.composite(self, &bytes)
                    if record { FileHandle.standardOutput.write(Data(bytes)) }
                    if stills.contains(frame) {
                        let bitmap =
                            CGBitmapInfo.byteOrder32Little.rawValue
                            | CGImageAlphaInfo.premultipliedFirst.rawValue
                        let ctx = CGContext(
                            data: &bytes, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmap)!
                        try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(
                            using: .png, properties: [:])!.write(
                                to: out.appendingPathComponent(String(format: "%04d.png", frame)))
                    }
                }
            }
        }
        if record { try samples.write(to: out.appendingPathComponent("mix.f32")) }
        try rows.write(to: out.appendingPathComponent("metrics.csv"), atomically: true, encoding: .utf8)
    }
}
