import AppKit

// Only the buttons intercept clicks. Status, particles and tips leave the
// water beneath them available for a throw, a stroke or a pinch.
final class Guide: NSView {
    private let tools = [
        ("1", "Add a duck", "duck"), ("2", "Add a beach ball", "volleyball"),
        ("3", "Add a bell", "bell"), ("4", "Recall the tugboat", "ferry"),
        ("c", "Switch camera angles", "camera.rotate"),
        ("f", "Feed the koi", "fish"), ("p", "Scatter petals", "leaf"),
        ("l", "Float a lantern", "flame"), ("s", "Skip a stone", "water.waves"),
        ("r", "Rain", "cloud.rain"), ("d", "Dusk", "moon.stars"),
        ("m", "Sound", "speaker.wave.2"), ("h", "Field guide", "questionmark"),
    ]
    private let modes = [
        ("a", "Free play", "ferry.fill"), ("g", "Star run", "star.fill"),
        ("j", "Pond toss", "circle.circle"), ("e", "Bell song", "bell.fill"), ("t", "Quiet", "leaf.fill"),
    ]
    private let gold = NSColor(srgbRed: 1, green: 0.81, blue: 0.48, alpha: 1)
    private let cream = NSColor(srgbRed: 1, green: 0.91, blue: 0.72, alpha: 1)
    private let ink = NSColor(srgbRed: 0.035, green: 0.096, blue: 0.106, alpha: 1)
    private let tabs = NSView(), shelf = NSView(), card = NSView()
    private let status = NSView(), hint = NSView()
    private let score = NSTextField(labelWithString: ""), label = NSTextField(labelWithString: "")
    private let gauge = NSView(), fill = NSView()
    private let bolt = NSImageView()
    private let close = NSButton(title: "Close guide    H", target: nil, action: nil)
    private var buttons = [NSButton](), segments = [NSButton](), toys = [NSButton]()
    private var marked = -1, hovered = -1
    private var showFuel = false
    private var statusWidth: CGFloat = 0, tipWidth: CGFloat = 0
    private var showingHelp = false
    private var showingStatus = false, showingTip = false, tipAboveShelf = false
    var animated = true
    var active = false
    var help = false
    var action: ((String) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        panel(tabs, 20)
        panel(status, 15)
        panel(shelf, 25)
        panel(hint, 14)
        panel(card, 23, opacity: 0.96)
        makeTabs()
        makeShelf()
        makeGuide()
        for (view, text) in [(status, score), (hint, label)] {
            text.textColor = .white
            text.alignment = .center
            text.font = .systemFont(ofSize: 13, weight: .medium)
            text.lineBreakMode = .byTruncatingTail
            view.addSubview(text)
        }
        score.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        bolt.image = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "Boost")
        bolt.contentTintColor = gold
        status.addSubview(bolt)
        gauge.wantsLayer = true
        gauge.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
        gauge.layer?.cornerRadius = 2
        status.addSubview(gauge)
        fill.wantsLayer = true
        fill.layer?.cornerRadius = 2
        gauge.addSubview(fill)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func panel(_ v: NSView, _ radius: CGFloat, opacity: CGFloat = 0.88) {
        v.wantsLayer = true
        v.layer?.backgroundColor = ink.withAlphaComponent(opacity).cgColor
        v.layer?.cornerRadius = radius
        v.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        v.layer?.borderWidth = 0.7
        v.layer?.shadowColor = NSColor.black.cgColor
        v.layer?.shadowOpacity = 0.20
        v.layer?.shadowOffset = CGSize(width: 0, height: -2)
        v.layer?.shadowRadius = 8
        v.layer?.masksToBounds = false
        v.alphaValue = v === tabs ? 1 : 0
        addSubview(v)
    }

    private func configure(_ button: NSButton, _ tag: Int, _ text: String) {
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imageScaling = .scaleProportionallyDown
        button.toolTip = text
        button.tag = tag
        button.target = self
        button.action = #selector(chosen)
        button.refusesFirstResponder = true
        button.setAccessibilityLabel(text)
    }

    private func makeTabs() {
        for (i, mode) in modes.enumerated() {
            let b = NSButton(title: mode.1, target: nil, action: nil)
            configure(b, i, mode.1 + "   " + mode.0.uppercased())
            b.wantsLayer = true
            b.layer?.cornerRadius = 16
            b.frame = NSRect(x: 4 + i * 104, y: 4, width: 104, height: 32)
            tabs.addSubview(b)
            segments.append(b)
        }
        tintTabs(0, hover: -1)
    }

    private func tintTabs(_ index: Int, hover: Int) {
        guard index != marked || hover != hovered else { return }
        marked = index
        hovered = hover
        for (i, b) in segments.enumerated() {
            let selected = index == i
            let fg = selected ? ink : NSColor.white.withAlphaComponent(hover == i ? 1 : 0.89)
            let bg = selected ? cream : NSColor.white.withAlphaComponent(hover == i ? 0.13 : 0)
            b.layer?.backgroundColor = bg.cgColor
            // An attachment centers each symbol and caption as one unit.
            let text = NSMutableAttributedString()
            if let icon = NSImage(systemSymbolName: modes[i].2, accessibilityDescription: nil) {
                let glyph = NSTextAttachment()
                let size = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
                glyph.image = icon.withSymbolConfiguration(size.applying(.init(paletteColors: [fg])))
                glyph.bounds = NSRect(x: 0, y: -2, width: 14, height: 14)
                text.append(NSAttributedString(attachment: glyph))
            }
            text.append(
                NSAttributedString(
                    string: "  " + modes[i].1,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold), .foregroundColor: fg,
                    ]))
            b.attributedTitle = text
            b.setAccessibilityValue(selected ? 1 : 0)
        }
    }

    // Draw the rubber duck in the same stroke weight as the system icons.
    private func duck() -> NSImage {
        let image = NSImage(size: NSSize(width: 19, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let path = NSBezierPath()
            path.lineWidth = 1.25
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            path.move(to: NSPoint(x: 1.5, y: 9))
            path.curve(
                to: NSPoint(x: 7.5, y: 8.5), controlPoint1: NSPoint(x: 4, y: 7),
                controlPoint2: NSPoint(x: 5, y: 10))
            path.curve(
                to: NSPoint(x: 15.3, y: 12.7), controlPoint1: NSPoint(x: 4.5, y: 17),
                controlPoint2: NSPoint(x: 14, y: 19))
            path.line(to: NSPoint(x: 18, y: 12))
            path.curve(
                to: NSPoint(x: 14.5, y: 9), controlPoint1: NSPoint(x: 17.5, y: 10),
                controlPoint2: NSPoint(x: 16, y: 9))
            path.curve(
                to: NSPoint(x: 1.5, y: 9), controlPoint1: NSPoint(x: 19, y: 0),
                controlPoint2: NSPoint(x: 1, y: 0))
            path.move(to: NSPoint(x: 6, y: 6.7))
            path.curve(
                to: NSPoint(x: 10, y: 6), controlPoint1: NSPoint(x: 6, y: 5.5),
                controlPoint2: NSPoint(x: 8, y: 4.7))
            path.stroke()
            NSBezierPath(ovalIn: NSRect(x: 11.5, y: 12, width: 1.6, height: 1.6)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func makeShelf() {
        for (i, tool) in tools.enumerated() {
            let tooltip = tool.1 + "   " + tool.0.uppercased()
            let icon =
                tool.2 == "duck"
                ? duck() : NSImage(systemSymbolName: tool.2, accessibilityDescription: tooltip)
            let b = NSButton(image: icon ?? NSImage(), target: nil, action: nil)
            configure(b, i, tooltip)
            let x = 8 + i * 44 + (i > 4 ? 14 : 0) + (i > 8 ? 14 : 0)
            b.frame = NSRect(x: x, y: 5, width: 40, height: 40)
            buttons.append(b)
            shelf.addSubview(b)
        }
        for x in [233, 423] {
            let line = NSBox(frame: NSRect(x: x, y: 14, width: 1, height: 22))
            line.boxType = .separator
            shelf.addSubview(line)
        }
    }

    private func makeGuide() {
        func text(_ title: String, _ x: Int, _ y: Int, _ width: Int, key: Bool = false) {
            let item = NSTextField(labelWithString: title)
            item.font = .systemFont(ofSize: 12.5, weight: key ? .semibold : .regular)
            item.textColor = key ? cream : .white
            item.frame = NSRect(x: x, y: y, width: width, height: 20)
            card.addSubview(item)
        }
        let title = NSTextField(labelWithString: "After Rain")
        title.font = NSFont(name: "Baskerville", size: 31)
        title.textColor = cream
        title.frame = NSRect(x: 25, y: 249, width: 304, height: 40)
        card.addSubview(title)
        configure(close, 0, "Close guide   H")
        close.font = .systemFont(ofSize: 12, weight: .medium)
        close.wantsLayer = true
        close.layer?.cornerRadius = 14
        close.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.10).cgColor
        close.frame = NSRect(x: 471, y: 255, width: 119, height: 28)
        card.addSubview(close)
        let line = NSBox(frame: NSRect(x: 26, y: 46, width: 564, height: 1))
        line.boxType = .separator
        card.addSubview(line)
        for (i, name) in ["Add a duck", "Add a ball", "Add a bell", "Recall the boat"].enumerated() {
            let b = NSButton(title: name, target: nil, action: nil)
            configure(b, i + 1, name + "   " + String(i + 1))
            b.frame = NSRect(x: 26 + i * 143, y: 205, width: 135, height: 30)
            b.wantsLayer = true
            b.layer?.cornerRadius = 10
            b.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
            let caption = NSMutableAttributedString(
                string: String(i + 1) + "   ",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12.5, weight: .bold), .foregroundColor: gold,
                ])
            caption.append(
                NSAttributedString(
                    string: name,
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
                        .foregroundColor: NSColor.white,
                    ]))
            b.attributedTitle = caption
            toys.append(b)
            card.addSubview(b)
        }
        let left = [
            ("Arrows", "Drive the tugboat"),
            ("Shift", "Boost while moving"),
            ("Option-click", "Steer in free play"),
            ("B", "Sound the horn to call ducks"),
            ("G", "Tap stars to steer in Star run"),
            ("J", "Flick a ball into the ring"),
            ("E", "Repeat the bell melody"),
        ]
        let right = [
            ("Tap or drag", "Feed koi or stir the water"),
            ("Right-drag", "Skip a stone"),
            ("Draw a loop", "Call a bloom on open water"),
            ("Circle a duck", "Hatch another duck"),
            ("C", "Switch camera angles"),
            ("Pinch / scroll", "Zoom in or out"),
            ("Shift-drag", "Pan across the pond"),
        ]
        for (column, rows) in [left, right].enumerated() {
            for (i, row) in rows.enumerated() {
                let x = 27 + column * 292
                let y = 175 - 20 * i
                text(row.0, x, y, 87, key: true)
                text(row.1, x + 90, y, 188)
            }
        }
        for (x, key, name) in [
            (27, "Esc", "Exit activity"), (212, "Return", "Play again"), (411, "Space", "Reset pond"),
        ] {
            text(key, x, 13, 50, key: true)
            text(name, x + 52, 13, 116)
        }
    }

    override func layout() {
        super.layout()
        let mid = bounds.midX
        tabs.frame = NSRect(x: mid - 264, y: bounds.maxY - 76, width: 528, height: 40)
        shelf.frame = NSRect(x: mid - 308, y: 23, width: 616, height: 50)
        card.frame = NSRect(x: mid - 308, y: max(86, bounds.midY - 130), width: 616, height: 302)
        let w = min(bounds.width - 28, statusWidth)
        status.frame = NSRect(x: mid - w / 2, y: tabs.frame.minY - 37, width: w, height: 30)
        score.frame = NSRect(x: 12, y: 6, width: max(0, w - (showFuel ? 90 : 24)), height: 18)
        bolt.frame = NSRect(x: w - 73, y: 8, width: 12, height: 14)
        gauge.frame = NSRect(x: w - 57, y: 13, width: 42, height: 4)
        let h = min(bounds.width - 28, tipWidth)
        hint.frame = NSRect(x: mid - h / 2, y: tipAboveShelf ? 82 : 24, width: h, height: 28)
        label.frame = NSRect(x: 12, y: 5, width: max(0, h - 24), height: 18)
    }

    @objc private func chosen(_ sender: NSButton) {
        if sender.superview === card {
            action?(sender === close ? "h" : String(sender.tag))
        } else {
            action?(sender.superview === tabs ? modes[sender.tag].0 : tools[sender.tag].0)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Hit the full capsule even when the pointer is on its image or text.
        func hit(_ view: NSView, _ candidates: [NSButton]) -> NSButton? {
            let local = view.convert(point, from: superview)
            return candidates.first { $0.frame.contains(local) }
        }
        if help, let button = hit(card, toys + [close]) { return button }
        if !help, let button = hit(tabs, segments) { return button }
        return active ? hit(shelf, buttons) : nil
    }

    private func fade(_ view: NSView, _ visible: Bool) {
        let alpha: CGFloat = visible ? 1 : 0
        if !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            view.alphaValue = alpha
        } else {
            NSAnimationContext.runAnimationGroup { c in
                c.duration = visible ? 0.18 : 0.28
                view.animator().alphaValue = alpha
            }
        }
    }

    private func updateStatus(_ engine: Engine, _ show: Bool) {
        let play = engine.play
        let text = show ? play.status : ""
        if showingStatus != !text.isEmpty {
            showingStatus = !text.isEmpty
            fade(status, showingStatus)
        }
        guard showingStatus else { return }
        let fuel = show && play.mode == .stars && !play.complete
        if score.stringValue != text || fuel != showFuel {
            score.stringValue = text
            showFuel = fuel
            gauge.isHidden = !fuel
            bolt.isHidden = !fuel
            statusWidth = ceil(score.intrinsicContentSize.width) + (fuel ? 94 : 28)
            needsLayout = true
        }
        if fuel {
            let color = engine.harbor.boosting ? NSColor.white : gold
            if bolt.contentTintColor != color { bolt.contentTintColor = color }
            fill.layer?.backgroundColor = color.cgColor
            let amount = CGFloat(engine.harbor.fuel)
            fill.frame = NSRect(x: 0, y: 0, width: round(42 * amount), height: 4)
        }
    }

    func update(_ e: Engine, cursor: NSPoint, visible: Bool, tip: String, selected: String) {
        let index =
            !e.playing
            ? 4 : e.play.mode == .stars ? 1 : e.play.mode == .hoops ? 2 : e.play.mode == .free ? 0 : 3
        let activity = e.playing && e.play.mode != .free
        let top = tabs.convert(cursor, from: self)
        tintTabs(index, hover: segments.firstIndex { $0.frame.contains(top) } ?? -1)
        if showingHelp != help {
            showingHelp = help
            fade(card, help)
            fade(tabs, !help)
        }
        updateStatus(e, activity && !help)
        if active != visible {
            active = visible
            needsLayout = true
            fade(shelf, visible)
        }
        let bottom = shelf.convert(cursor, from: self)
        let i = buttons.firstIndex { $0.frame.contains(bottom) } ?? -1
        let feedback = e.playing ? e.play.feedback : ""
        let message: String
        if help {
            message = ""
        } else if visible && i >= 0 {
            message = buttons[i].toolTip ?? ""
        } else if !selected.isEmpty {
            message = tip
        } else if !feedback.isEmpty {
            message = feedback
        } else {
            message = visible && !activity ? tip : ""
        }
        if showingTip != !message.isEmpty {
            showingTip = !message.isEmpty
            fade(hint, showingTip)
        }
        if showingTip && (message != label.stringValue || active != tipAboveShelf) {
            tipAboveShelf = active
            label.stringValue = message
            tipWidth = ceil(label.intrinsicContentSize.width) + 28
            needsLayout = true
        }
        for j in buttons.indices {
            let key = tools[j].0
            let active =
                key == selected || (key == "r" && e.pond.rainTarget > 0)
                || (key == "d" && e.pond.duskTarget > 0) || (key == "m" && e.audio.muted)
                || (key == "h" && help)
            let tint = active ? gold : NSColor.white.withAlphaComponent(i == j ? 1 : 0.75)
            if buttons[j].contentTintColor != tint { buttons[j].contentTintColor = tint }
            if key == "m" {
                let title = e.audio.muted ? "Turn sound on   M" : "Mute sound   M"
                if buttons[j].toolTip != title {
                    buttons[j].toolTip = title
                    buttons[j].setAccessibilityLabel(title)
                    buttons[j].image = NSImage(
                        systemSymbolName: e.audio.muted ? "speaker.slash" : "speaker.wave.2",
                        accessibilityDescription: title)
                }
            }
        }
    }
}
