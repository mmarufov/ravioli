import Foundation
import simd

final class Engine {
    let pond = Pond()
    let school = School()
    let effects = Garden()
    var goalZoom: Float = 1
    var goalCenter = V.zero
    func feed(_ p: V) {
        school.feed(p)
        pond.impulse(p, 0.38)
    }
    func magnify(_ v: Float, at: V) { goalZoom *= exp(v) }
    func step() {
        pond.step()
        school.step(pond)
        effects.step(pond, school, 1 / goalZoom)
    }
}
@main struct Review {
    static func main() {
        for zoom: Float in [1, 1.5, 2, 3.5] {
            let e = Engine()
            e.goalZoom = zoom
            let r = 50 / (730 * zoom)
            e.pond.press(V(r, 0))
            for i in 1...60 {
                let a = 2 * Float.pi * Float(i) / 60
                e.pond.drag(r * V(cos(a), sin(a)))
                e.step()
                e.step()
            }
            precondition(e.effects.blooms == 1)
            print("zoom", zoom, "radius", r, "held", e.pond.held as Any, "blooms", e.effects.blooms)
        }
        let e = Engine()
        var bites = [Int]()
        var skips = [Int]()
        var lights = [Int]()
        var frame = 0
        e.pond.onSound = { [weak e] sound, p, i in
            if sound == "eat" { bites.append(frame) }
            if sound == "skip" { skips.append(frame) }
            if sound == "chime" { lights.append(frame) }
            e?.effects.event(sound, p, i)
        }
        var nearest: Float = .infinity
        var close = [Int]()
        for f in 0..<1440 {
            frame = f
            e.showcase(f)
            e.step()
            e.step()
            let fish = e.school.fish
            var overlap = false
            for i in fish.indices {
                for j in (i + 1)..<fish.count where abs(fish[i].depth - fish[j].depth) < 0.04 {
                    let d = distance(fish[i].middle, fish[j].middle)
                    nearest = min(nearest, d)
                    if d < 0.045 { overlap = true }
                }
            }
            if overlap { close.append(f) }
        }
        precondition(bites.count == 12 && skips.count == 10 && e.effects.blooms == 2)
        precondition(e.effects.answers == 3 && lights.count == 8)
        precondition(close.count < 60)
        print(
            "tour events", bites, skips, lights, e.effects.blooms, "close fish", close.count, nearest,
            "examples", close.prefix(10))
        let plain = Engine()
        plain.pond.press(.zero)
        for i in 0...50 {
            plain.pond.drag(V(Float(i) / 100, 0))
            plain.step()
        }
        precondition(plain.effects.blooms == 0)
        let p = Pond()
        p.lantern(V(0.79, 0))
        p.advance(60)
        p.press(p.bodies.last!.p)
        for frame in 1...20 {
            p.drag(V(0.79 + Float(frame) * 0.011, 0))
            p.advance(2)
        }
        p.release()
        p.advance(100)
        print("lamp after bank release", p.bodies.last!.p, p.bodies.last!.extent)
    }
}
extension Pond { func advance(_ n: Int) { for _ in 0..<n { step() } } }
