import MetalKit

final class Canvas: MTKView, MTKViewDelegate {
    #if WINDOW_TEST
        let probe = Probe()
    #endif
    let engine: Engine
    var last = 0.0, carry = 0.0
    var start = CACurrentMediaTime()
    var toolbarAim = false
    var tip = ""
    var anchor = V.zero, aim: V?
    var travel: Float = 0
    var directions = Set<UInt16>()
    var grip = V.zero
    var steering = false
    var panStart: V?
    var cursor = NSPoint(x: -20, y: -20)
    var selected = ""
    var tapTime = 0.0
    var inspected = false
    let guide = Guide(frame: .zero)
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    init(_ e: Engine) {
        engine = e
        super.init(frame: NSRect(x: 0, y: 0, width: 1168, height: 730), device: e.device)
        delegate = self
        preferredFramesPerSecond = 60
        (layer as? CAMetalLayer)?.maximumDrawableCount = 2
        clearColor = MTLClearColorMake(0.02, 0.1, 0.11, 1)
        guide.frame = bounds
        guide.action = { [weak self] k in self?.command(k, viaButton: true) }
        addSubview(guide)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited],
                owner: self, userInfo: nil))
    }
    required init(coder: NSCoder) { fatalError() }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        engine.aspect = Float(size.width / max(1, size.height))
    }
    func draw(in view: MTKView) {
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable else { return }
        #if WINDOW_TEST
            probe.handle(self, drawable)
        #endif
        let now = CACurrentMediaTime()
        if !engine.pond.down && engine.harbor.held == nil && aim == nil && bounds.contains(cursor) {
            engine.hover = engine.toy(at: engine.project(uv(cursor)))?.0.id
        }
        if engine.pond.held != nil || engine.harbor.held != nil {
            let direction = uv(cursor) - 0.5
            let edge = simd_clamp((abs(direction) - 0.43) * 14, V.zero, V(repeating: 1))
            engine.goalCenter = engine.constrain(
                engine.goalCenter + edge * direction * 0.015, engine.goalZoom)
            let p = engine.project(uv(cursor))
            if engine.harbor.held != nil {
                let h = engine.harbor
                if engine.play.mode == .hoops && travel < 0.015 && now - tapTime > 0.42 && h.aimPoint == nil {
                    h.aimBall(at: p)
                    if h.aimPoint != nil {
                        engine.play.tell("Point at the ring, then release")
                        NSCursor.crosshair.set()
                    }
                }
                if h.aimPoint != nil { h.aimBall(at: p) } else { h.drag(p + grip) }
            } else {
                engine.pond.drag(p)
            }
        } else if engine.playing && engine.goalZoom > 1
            && (engine.harbor.destination != nil || !directions.isEmpty) && panStart == nil
        {
            engine.goalCenter = engine.constrain(engine.harbor.boat.p, engine.goalZoom)
        }
        carry += last == 0 ? 0 : min(0.066, now - last)
        last = now
        if guide.help && engine.play.active { carry = 0 }
        while carry >= 1.0 / 120 {
            engine.step()
            carry -= 1.0 / 120
        }
        let near = cursor.y >= 0 && cursor.y < 109
        let welcome = !inspected && now - start < 7
        let show = near || welcome || guide.help || !selected.isEmpty
        let hint =
            !selected.isEmpty
            ? tip
            : welcome
                ? "Arrow keys to drive    ·    Shift to boost    ·    Tap or flick a toy    ·    H for help"
                : ""
        guide.update(engine, cursor: cursor, visible: show, tip: hint, selected: selected)
        let cmd = engine.encode(pass)
        #if WINDOW_TEST
            probe.observe(cmd)
        #endif
        cmd.present(drawable)
        cmd.commit()
    }
    func uv(_ point: NSPoint) -> V { V(Float(point.x / bounds.width), 1 - Float(point.y / bounds.height)) }
    func update(_ event: NSEvent) -> V {
        cursor = convert(event.locationInWindow, from: nil)
        return engine.project(uv(cursor))
    }
    override func mouseMoved(with event: NSEvent) {
        let p = update(event)
        engine.hover = engine.toy(at: p)?.0.id
        if !selected.isEmpty || engine.play.mode == .stars {
            NSCursor.crosshair.set()
        } else if engine.hover != nil || engine.pond.pick(p) != nil {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }
    override func mouseExited(with event: NSEvent) {
        engine.hover = nil
        if !engine.pond.down && engine.harbor.held == nil { cursor = NSPoint(x: -20, y: -20) }
        NSCursor.arrow.set()
    }
    override func mouseDown(with event: NSEvent) {
        let p = update(event)
        inspected = true
        guard aim == nil else { return }
        if guide.help {
            guide.help = false
            return
        }
        if event.modifierFlags.contains(.shift) && engine.zoom > 1.01 {
            panStart = p
            NSCursor.closedHand.set()
            return
        }
        if !selected.isEmpty {
            let key = selected
            selected = ""
            if key == "s" { beginAim(p, fromToolbar: true) } else { command(key, viaButton: false) }
            return
        }
        engine.goalZoom = engine.zoom
        engine.goalCenter = engine.center
        anchor = p
        tapTime = CACurrentMediaTime()
        travel = 0
        if engine.play.mode == .echo, let (toy, _) = engine.toy(at: p) {
            engine.play.note(-toy.id - 1, engine.pond)
            return
        }
        if engine.playing && engine.play.mode != .echo
            && (engine.play.mode == .stars || event.modifierFlags.contains(.option))
        {
            steering = true
            pilot(p)
            return
        }
        if let (toy, delta) = engine.toy(at: p) {
            grip = delta
            engine.harbor.press(toy.id, p + delta)
            engine.hover = toy.id
            NSCursor.closedHand.set()
            return
        }
        engine.pond.press(p)
        engine.effects.trace(engine.pond, engine.span.y)
        if engine.pond.held != nil { NSCursor.closedHand.set() }
    }
    override func mouseDragged(with event: NSEvent) {
        let p = update(event)
        if let q = panStart {
            engine.goalCenter = engine.constrain(engine.center + q - p, engine.goalZoom)
        } else if steering {
            pilot(p)
        } else if engine.harbor.held != nil {
            travel = max(travel, distance(anchor, p))
            if engine.harbor.aimPoint != nil {
                engine.harbor.aimBall(at: p)
            } else {
                engine.harbor.drag(p + grip)
            }
        } else if let a = aim, toolbarAim {
            engine.effects.aim = (a, p)
        } else {
            travel = max(travel, distance(anchor, p))
            engine.pond.drag(p)
            engine.effects.trace(engine.pond, engine.span.y)
        }
    }
    override func mouseUp(with event: NSEvent) {
        let p = update(event)
        panStart = nil
        steering = false
        if let id = engine.harbor.held {
            let tap = CACurrentMediaTime() - tapTime < 0.31 && max(travel, distance(anchor, p)) < 0.011
            if engine.harbor.aimPoint != nil {
                engine.harbor.aimBall(at: p)
            } else {
                engine.harbor.drag(p + grip)
            }
            if tap, let toy = engine.harbor.toys.first(where: { $0.id == id }) { engine.play.touch(toy) }
            engine.play.release(id, engine.harbor, tap: tap)
            engine.harbor.release(engine.pond, tap: tap)
        }
        if toolbarAim { endAim(p) }
        if engine.pond.down {
            engine.pond.drag(p)
            engine.effects.trace(engine.pond, engine.span.y)
            let quick = CACurrentMediaTime() - tapTime < 0.31 && max(travel, distance(anchor, p)) < 0.011
            if quick && engine.pond.held == nil { engine.school.feed(p) }
            engine.pond.release()
        }
        mouseMoved(with: event)
    }
    override func rightMouseDown(with event: NSEvent) {
        guard !guide.help, aim == nil, !engine.pond.down, panStart == nil, engine.harbor.held == nil,
            !steering
        else { return }
        beginAim(update(event), fromToolbar: false)
    }
    func beginAim(_ p: V, fromToolbar: Bool) {
        toolbarAim = fromToolbar
        selected = ""
        inspected = true
        aim = p
        engine.effects.aim = (p, p)
        NSCursor.crosshair.set()
    }
    override func rightMouseDragged(with event: NSEvent) {
        if let a = aim, !toolbarAim { engine.effects.aim = (a, update(event)) }
    }
    override func rightMouseUp(with event: NSEvent) {
        guard !toolbarAim, aim != nil else { return }
        endAim(update(event))
        mouseMoved(with: event)
    }
    func endAim(_ p: V) {
        if let a = aim { throwStone(a, p - a) }
        toolbarAim = false
        aim = nil
        engine.effects.aim = nil
    }
    func throwStone(_ a: V, _ direction: V) {
        let d = length(direction) > 0.012 ? direction : (a.x > 0 ? V(-0.31, -0.08) : V(0.31, -0.08))
        engine.pond.toss(a, normalize(d) * min(1.45, 0.52 + length(d) * 3.2))
    }
    override func scrollWheel(with event: NSEvent) {
        guard !engine.pond.down, aim == nil, engine.harbor.held == nil else { return }
        _ = update(event)
        let rate: Float = event.hasPreciseScrollingDeltas ? 0.004 : 0.08
        engine.magnify(Float(event.scrollingDeltaY) * rate, at: uv(cursor))
    }
    override func magnify(with event: NSEvent) {
        guard !engine.pond.down, aim == nil, engine.harbor.held == nil else { return }
        _ = update(event)
        engine.magnify(Float(event.magnification), at: uv(cursor))
    }
    func cancel() {
        toolbarAim = false
        aim = nil
        engine.effects.aim = nil
        panStart = nil
        selected = ""
        directions.removeAll()
        steering = false
        engine.harbor.cancel()
        engine.play.destination = nil
        engine.hover = nil
        engine.pond.cancel()
        NSCursor.arrow.set()
    }
    func command(_ key: String, viaButton: Bool) {
        let p = bounds.contains(cursor) ? engine.project(uv(cursor)) : engine.center
        inspected = true
        if engine.play.mode == .echo, !viaButton, let i = Int(key), (1...4).contains(i) {
            engine.play.note(i - 1, engine.pond)
            return
        }
        if engine.play.mode == .echo, viaButton, ["1", "2", "3", "4"].contains(key) { engine.start(.free) }
        let placement = ["l", "f", "p", "s", "1", "2", "3", "4"].contains(key)
        if placement
            && (engine.pond.down || panStart != nil || aim != nil || engine.harbor.held != nil || steering)
        {
            return
        }
        if !viaButton && placement {
            selected = ""
            guide.help = false
        }
        if viaButton && placement {
            guide.help = false
            selected = selected == key ? "" : key
            tip = [
                "l": "Tap to float a lantern", "f": "Tap to feed the koi", "p": "Tap to scatter petals",
                "s": "Drag toward your target, then release",
                "1": "Click to add a duck", "2": "Click to add a beach ball",
                "3": "Click to moor a bell", "4": "Click to bring the tugboat here",
            ][key]!
            return
        }
        let pond = engine.pond
        switch key {
        case "a", "g", "j", "e", "t":
            cancel()
            guide.help = false
            if key == "t" && (engine.playing || viaButton) {
                engine.play.start(.free, pond, engine.harbor)
                engine.playing = false
                engine.goalTilt = 0
            } else {
                engine.start(key == "g" ? .stars : key == "j" ? .hoops : key == "e" ? .echo : .free)
            }
        case "1", "2", "3", "4":
            if !engine.playing { engine.start(.free) }
            if key == "4" && engine.play.mode == .stars { engine.start(.free) }
            engine.harbor.spawn(Int(key)! % 4, p, pond)
        case "c":
            guard engine.harbor.held == nil && !pond.down else { return }
            if !engine.playing {
                engine.start(.free)
            } else {
                engine.goalTilt = engine.goalTilt == 0 ? 0.65 : engine.goalTilt < 0.8 ? 0.91 : 0
            }
        case "b":
            if !engine.playing || engine.play.mode == .echo { engine.start(.free) }
            engine.harbor.horn(pond)
            engine.play.flash[0] = 1
        case "f": engine.feed(p)
        case "s": throwStone(p, .zero)
        case "p": pond.shed(p)
        case "l": pond.lantern(p)
        case "r": pond.rainTarget = 1 - pond.rainTarget
        case "d": pond.duskTarget = 1 - pond.duskTarget
        case "m": engine.audio.muted.toggle()
        case "h", "?":
            cancel()
            guide.help.toggle()
        case " ":
            cancel()
            engine.reset()
            guide.help = false
            start = CACurrentMediaTime()
        case "0":
            engine.goalZoom = 1
            engine.goalCenter = .zero
        case "q": NSApp.terminate(nil)
        default: break
        }
    }
    override func keyDown(with event: NSEvent) {
        if event.isARepeat || !event.modifierFlags.intersection([.command, .control]).isEmpty { return }
        if (123...126).contains(event.keyCode) {
            setDrive(event.keyCode, pressed: true, flags: event.modifierFlags)
            return
        }
        if event.keyCode == 36 && engine.play.complete {
            cancel()
            engine.start(engine.play.mode)
            return
        }
        if event.keyCode == 53 {
            let exit =
                !guide.help && selected.isEmpty && aim == nil && engine.harbor.held == nil
                && !engine.pond.down
            cancel()
            if exit && engine.play.mode != .free { engine.start(.free) }
            guide.help = false
            return
        }
        command(event.charactersIgnoringModifiers?.lowercased() ?? "", viaButton: false)
    }
    override func keyUp(with event: NSEvent) {
        if (123...126).contains(event.keyCode) {
            setDrive(event.keyCode, pressed: false, flags: event.modifierFlags)
        }
    }
    override func flagsChanged(with event: NSEvent) {
        engine.harbor.boost = event.modifierFlags.contains(.shift)
    }
}
final class Session: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var canvas: Canvas?
    func applicationDidFinishLaunching(_ n: Notification) {
        let menu = NSMenu()
        let file = NSMenu()
        file.addItem(
            withTitle: "Quit After Rain", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let first = NSMenuItem()
        first.submenu = file
        menu.addItem(first)
        let view = NSMenu(title: "View")
        let full = view.addItem(
            withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)),
            keyEquivalent: "f")
        full.keyEquivalentModifierMask = [.command, .control]
        view.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let second = NSMenuItem()
        second.submenu = view
        menu.addItem(second)
        NSApp.mainMenu = menu
        do {
            #if WINDOW_TEST
                let began = CACurrentMediaTime()
            #endif
            let v = Canvas(try Engine())
            #if WINDOW_TEST
                v.probe.clock = began
                v.engine.audio.muted = true
            #endif
            canvas = v
            window = NSWindow(
                contentRect: v.frame,
                styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            window.delegate = self
            window.title = "After Rain Harbor"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(srgbRed: 0.02, green: 0.1, blue: 0.11, alpha: 1)
            window.contentView = v
            window.minSize = NSSize(width: 670, height: 430)
            window.acceptsMouseMovedEvents = true
            window.center()
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(v)
            v.engine.audio.start()
            NSApp.activate(ignoringOtherApps: true)
        } catch {
            NSApp.presentError(error)
            NSApp.terminate(nil)
        }
    }
    func windowDidResignKey(_ notification: Notification) { canvas?.cancel() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
let args = CommandLine.arguments
if args.count >= 3 && args[1] == "--replay" {
    do {
        try Engine().replay(args[2], args.count > 3 ? args[3] : "shots", args.count > 4 ? Int(args[4])! : 600)
    } catch {
        fputs("\(error)\n", stderr)
        exit(1)
    }
} else {
    let app = NSApplication.shared
    let session = Session()
    app.delegate = session
    app.setActivationPolicy(.regular)
    app.run()
}
