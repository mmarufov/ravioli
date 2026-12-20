// In-process integration harness for a separate build. Route synthetic local
// AppKit events to this window only. Presentation times come from Metal.
import MetalKit

class Probe {
    func check(_ ok: Bool, _ msg: String = "", line: Int = #line) {
        if !ok {
            fputs("Failed on frame \(frames-1) line \(line) \(msg)\n", stderr)
            exit(1)
        }
    }
    var frames = 0
    var draws = [Double](), gpu = [Double]()
    var requested: Double?
    var times = [Double]()
    var latency = [Double]()
    var clock = 0.0
    var tested = false
    func handle(_ v: Canvas, _ drawable: CAMetalDrawable) {
        let w = v.window!
        let engine = v.engine
        let pond = engine.pond
        let f = frames
        frames += 1
        if f >= 20 { draws.append(CACurrentMediaTime()) }
        #if CADENCE
            let lengthInFrames = 380
        #else
            let lengthInFrames = 845
        #endif
        if f == lengthInFrames {
            finish()
            return
        }
        func mouse(_ type: NSEvent.EventType, _ q: V) {
            let p = (q - engine.center) / engine.span + 0.5
            let location = NSPoint(x: CGFloat(p.x) * v.bounds.width, y: CGFloat(1 - p.y) * v.bounds.height)
            let e = NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                eventNumber: f, clickCount: 1, pressure: 1)!
            requested = CACurrentMediaTime()
            w.sendEvent(e)
        }
        func key(_ k: String, _ code: UInt16 = 0, _ down: Bool = true) {
            let e = NSEvent.keyEvent(
                with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                characters: k, charactersIgnoringModifiers: k, isARepeat: false, keyCode: code)!
            w.sendEvent(e)
        }
        #if CADENCE
            switch f {
            case 0:
                print(
                    "visible", w.isVisible, "size", drawable.texture.width, drawable.texture.height,
                    "ms to first draw", (CACurrentMediaTime() - clock) * 1000)
            case 21:
                mouse(.leftMouseDown, V(0.17, 0))
                check(pond.down && pond.held == nil)
            case 22..<202:
                let a = Float(f - 21) * 0.052
                mouse(.leftMouseDragged, V(0.17 * cos(a), 0.17 * sin(a)))
            case 202:
                mouse(.leftMouseUp, V(-0.17, 0))
                check(!pond.down)
            case 360: tested = true
            default: break
            }
        #else
            switch f {
            case 0:
                print(
                    "visible", w.isVisible, "size", drawable.texture.width, drawable.texture.height,
                    "ms to first draw", (CACurrentMediaTime() - clock) * 1000)
            case 14:
                // The first frame with the startup shelf visible should hit its lantern button.
                let buttonPoint = NSPoint(x: v.bounds.midX + 42, y: 47)
                check(v.hitTest(buttonPoint) is NSButton, "shelf hit test")
                for dx in [-208, -104, 0, 104, 208] {
                    let q = NSPoint(x: v.bounds.midX + CGFloat(dx), y: v.bounds.maxY - 56)
                    check(v.hitTest(q) is NSButton, "top tabs")
                }
                key("t")
                check(!engine.playing)
            case 25:
                mouse(.leftMouseDown, .zero)
                check(pond.down)
            case 30:
                mouse(.leftMouseUp, .zero)
                check(engine.school.food.count == 4, "tap must feed")
            case 34:
                mouse(.leftMouseDown, pond.bodies[3].p)
                check(pond.held == 3)
                v.rightMouseDown(
                    with: NSEvent.mouseEvent(
                        with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: w.windowNumber, context: nil, eventNumber: f, clickCount: 1, pressure: 1
                    )!)
                check(v.aim == nil, "dual gestures")
            case 35..<75:
                mouse(.leftMouseDragged, V(-0.22 + Float(f - 34) * 0.01, 0.11))
            case 75:
                mouse(.leftMouseUp, V(0.19, 0.11))
                check(pond.held == nil && !pond.down && length(pond.bodies[3].v) > 0.03, "throw")
            case 87:
                mouse(.rightMouseDown, V(-0.5, -0.2))
                mouse(.rightMouseDragged, V(0, 0))
                check(engine.effects.aim != nil)
                mouse(.rightMouseUp, V(0, 0))
                check(pond.bodies.last?.kind == 4)
            case 102:
                v.command("l", viaButton: true)
                key("d")
                key("l")
                key("r")
                check(v.selected.isEmpty)
            case 108:
                check(pond.dusk > 0 && pond.rain > 0 && pond.bodies.contains { $0.kind == 5 })
                key("p")
                key("s")
            case 119:
                key("h")
                check(v.guide.help)
            case 146:
                key("h")
                check(!v.guide.help)
            case 150:
                mouse(.leftMouseDown, V(0.14, 0))
                check(
                    pond.down && pond.held == nil, "open water needed, held=\(String(describing:pond.held))")

            case 151..<240:
                let angle = Float(f - 150) * 0.081
                let p = V(0.14 * cos(angle), 0.14 * sin(angle))
                mouse(.leftMouseDragged, p)
                check(distance(pond.pointer, p) < 0.005, "stroke routing")
            case 240:
                mouse(.leftMouseUp, V(0.08, 0.11))
                check(engine.effects.blooms >= 1, "loop")
            case 258:
                engine.magnify(0.45, at: V(0.2, 0.61))
            case 265:
                check(distance(engine.project(V(0.2, 0.61)), V(-0.48, 0.11)) < 0.001)
            case 290:
                check(engine.zoom > 1.48 && engine.center.x < 0)
                key("0")
            case 321:
                mouse(.leftMouseDown, pond.bodies[1].p)
                check(pond.held == 1)
                v.cancel()
                check(!pond.down && pond.held == nil)
            case 334:
                key(" ")
                check(engine.pond.bodies.count == 22 && engine.school.food.isEmpty)
            case 344:
                let q = NSPoint(x: v.bounds.midX - 208, y: v.bounds.maxY - 56)
                let button = v.hitTest(q) as! NSButton
                _ = button.sendAction(button.action, to: button.target)
                check(engine.playing && engine.play.mode == .free, "open harbor")
            case 366:
                for t in engine.harbor.toys {
                    let projected = t.p - V(0, (t.z + 0.55 * t.r) * tan(engine.tilt))
                    check(engine.toy(at: projected)?.0.id == t.id, "projected toy \(t.id)")
                }
                key("b")
                key("1")
                key("2")
                key("3")
                check(engine.harbor.toys.count == 7)
                key(" ")
                key("c")
                check(engine.goalTilt > 0.8)
            case 382:
                let p = engine.harbor.boat.p - V(0, 0.065 * tan(engine.tilt))
                mouse(.leftMouseDown, p)
                check(engine.harbor.held == 0 && !pond.down, "3D grab")
                mouse(.leftMouseUp, p)
                check(engine.play.flash[0] != nil)
                key("\u{f700}", 126)
                check(engine.harbor.drive.y == 1, "arrow down")
            case 402:
                key("\u{f700}", 126, false)
                check(engine.harbor.drive.y == 0 && engine.harbor.boat.p.x > -0.36, "arrow release")
                key("g")
                check(engine.play.mode == .stars)
                let q = engine.play.target! - V(0, 0.065 * tan(engine.tilt))
                mouse(.leftMouseDown, q)
                mouse(.leftMouseUp, q)
                check(engine.harbor.destination == engine.play.target, "click to steer")
            case 487:
                check(engine.play.score == 1, "first star")
                key("\u{1b}", 53)
                check(engine.play.mode == .free, "exit run")
                key("j")
                let t = engine.harbor.toys[2]
                mouse(.leftMouseDown, t.p - V(0, (t.z + t.r * 0.54) * tan(engine.tilt)))
                check(engine.play.mode == .hoops && engine.harbor.held == 2, "grab ball")
            case 488..<511:
                mouse(.leftMouseDragged, V(0.37 - Float(f - 487) * 0.013, -0.32 + Float(f - 487) * 0.006))
            case 511:
                check(engine.harbor.landing != nil)
                mouse(.leftMouseUp, V(0.048, -0.17))
                check(engine.play.throwsTaken == 1 && engine.harbor.toys[2].airborne)
            case 551:
                check(!engine.harbor.toys[2].held)
                key(" ")
                key("j")
            case 567:
                let t = engine.harbor.toys[2]
                mouse(.leftMouseDown, t.p - V(0, (t.z + t.r * 0.54) * tan(engine.tilt)))
            case 605:
                check(engine.harbor.aimPoint != nil, "hold to aim")
                mouse(.leftMouseDragged, engine.play.target!)
                check(distance(engine.harbor.landing!, engine.play.target!) < 0.02, "aim prediction")
                mouse(.leftMouseUp, engine.play.target!)
            case 665:
                check(engine.play.score == 1, "aimed throw scored")
                key("e")
                check(engine.play.mode == .echo)
            case 812:
                let note = engine.play.song.sequence.first!
                let bell = engine.play.song.bells[note]
                mouse(.leftMouseDown, bell.p)
                mouse(.leftMouseUp, bell.p)
                check(engine.play.song.cursor == 1, "play note by clicking bell")
                key(String(engine.play.song.sequence[1] + 1))
                check(engine.play.song.cursor == 2, "key note")
                key("t")
                check(!engine.playing && engine.play.mode == .free)
            case 825: tested = true
            default: break
            }
        #endif
        let pending = requested
        requested = nil
        drawable.addPresentedHandler { [weak self] display in
            let time = display.presentedTime
            DispatchQueue.main.async {
                guard let self, time > 0 else { return }
                if f == 0 { print("first presented ms", (time - self.clock) * 1000) }
                if f >= 20 {
                    self.times.append(time)
                    if let pending { self.latency.append((time - pending) * 1000) }
                }
            }
        }
        lastRequest = pending
    }
    var lastRequest: Double?
    func observe(_ cmd: MTLCommandBuffer) {
        guard let when = lastRequest else { return }
        cmd.addCompletedHandler { [weak self] buffer in
            let dt = (buffer.gpuEndTime - when) * 1000
            DispatchQueue.main.async { self?.gpu.append(dt) }
        }
    }
    func finish() {
        func report(_ title: String, _ a: [Double]) {
            let b = a.sorted()
            guard !b.isEmpty else {
                print(title, "unavailable")
                return
            }
            print(title, "n", b.count, "p50", b[b.count / 2], "p95", b[b.count * 95 / 100], "max", b.last!)
        }
        report("draw interval ms", zip(draws.dropFirst(), draws).map { ($0 - $1) * 1000 })
        report("present interval ms", zip(times.dropFirst(), times).map { ($0 - $1) * 1000 })
        report("synthetic input to present ms", latency)
        report("synthetic input to GPU completion ms", gpu)
        check(tested)
        print("native window tests passed")
        NSApp.terminate(nil)
    }
}
