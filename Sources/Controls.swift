import MetalKit

extension Engine {
    // Project the hull, cabin and round toys separately. The base stays at
    // the waterline while the playable silhouette moves with lift and tilt.
    func toy(at p: V) -> (Toy, V)? {
        guard playing else { return nil }
        let tangent = tan(tilt)
        var picked: (Toy, V)?
        var nearest: Float = -.infinity
        for t in play.visibleToys(harbor) {
            func hit(_ along: Float, _ up: Float, _ radius: Float) {
                let height = t.z + up * t.r
                let delta = V(0, height * tangent)
                let offset = p + delta - t.p - t.forward * (along * t.r)
                let depth = t.p.y * sin(tilt) + height * cos(tilt)
                if length(offset * V(1, cos(tilt))) <= radius * t.r && depth >= nearest {
                    picked = (t, delta)
                    nearest = depth
                }
            }
            switch t.kind {
            case 0:
                for x: Float in [-0.56, 0, 0.56] { hit(x, 0.18, 0.55) }
                hit(-0.47, 0.85, 0.31)
                hit(0.10, 0.69, 0.57)
            case 1:
                hit(-0.14, 0.3, 0.91)
                hit(0.46, 0.75, 0.57)
            case 2: hit(0, 0.54, 1.04)
            default:
                hit(0, 0.26, 1.03)
                hit(0, 1.29, 0.85)
            }
        }
        return picked
    }

    func start(_ activity: Activity) {
        if !playing {
            playing = true
            goalTilt = 0.65
        }
        if activity != .free {
            goalCenter = .zero
            goalZoom = 1
        }
        play.start(activity, pond, harbor)
    }
}

extension Canvas {
    func setDrive(_ code: UInt16, pressed: Bool, flags: NSEvent.ModifierFlags) {
        if pressed {
            guard engine.playing, engine.play.mode != .echo, !guide.help else { return }
            inspected = true
            directions.insert(code)
        } else {
            directions.remove(code)
        }
        func axis(_ plus: UInt16, _ minus: UInt16) -> Float {
            (directions.contains(plus) ? 1 : 0) - (directions.contains(minus) ? 1 : 0)
        }
        engine.harbor.drive = V(axis(124, 123), axis(126, 125))
        engine.harbor.boost = flags.contains(.shift)
    }
    func pilot(_ p: V) {
        var q = p
        if engine.play.mode == .stars, let star = engine.play.target {
            let projected = star - V(0, 0.065 * tan(engine.tilt))
            if distance(p, star) < 0.11 || distance(p, projected) < 0.11 { q = star }
        }
        engine.play.steer(q, engine.harbor)
    }
}
