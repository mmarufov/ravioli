import Foundation
import simd

enum Activity: String {
    case free = "Toy harbor"
    case stars = "Star run"
    case hoops = "Pond toss"
    case echo = "Bell song"
}

/// Activities share the pond and its fixed-step clock with free play.
final class Play {
    let song = BellSong()
    var mode = Activity.free
    func visibleToys(_ harbor: Harbor) -> [Toy] { mode == .echo ? song.bells : harbor.toys }
    var target: V?
    var destination: V?
    var score = 0, throwsTaken = 0
    var rounds = 0
    var clock = 0
    var best = [Activity: Int]()
    var flash = [Int: Float]()
    private var steam: Float = 0
    private var started = false
    private var armedBall: Int?
    private var airborneTravel: V?
    private var feedbackTick = 0
    private var notice = ""
    private var course = [V]()
    private var fireworks = [Burst]()
    private var rng = RNG(state: 8907)
    private var previousBlooms = 0
    var complete: Bool { mode == .echo ? song.complete : mode != .free && target == nil }
    var active: Bool { mode != .free && !complete }
    var feedback: String { feedbackTick > 0 ? notice : "" }
    var elapsed: String { String(format: "%.1f s", Double(clock) / 120) }
    func time(_ value: Int) -> String {
        mode == .stars ? String(format: "%.1f s", Double(value) / 120) : "\(value) throws"
    }
    var status: String {
        if mode == .echo {
            if complete {
                return
                    "Song complete    ·    Mistakes \(song.misses)    ·    Best \(best[.echo] ?? song.misses)    ·    Return to replay"
            }
            let instruction =
                song.listening
                ? "Watch and listen"
                : "Tap the bells in order or use 1 to 4    ·    \(song.cursor) / \(song.count)"
            return "Verse \(score+1) of 3    ·    \(instruction)"
        }
        if complete {
            let record = best[mode].map(time) ?? ""
            let result = time(mode == .stars ? clock : throwsTaken)
            return "Complete in \(result)    ·    Best \(record)    ·    Return to replay"
        }
        if mode == .stars {
            return
                "\(score) / \(course.count)   ·   \(elapsed)   ·   Tap each star to steer, or use the arrow keys"
        }
        if mode == .hoops {
            return
                "\(score) / \(course.count)   ·   \(throwsTaken) throws   ·   Flick the ball or hold it still to aim"
        }
        return ""
    }
    func start(_ activity: Activity, _ pond: Pond, _ harbor: Harbor) {
        mode = activity
        score = 0
        clock = 0
        throwsTaken = 0
        started = false
        armedBall = nil
        airborneTravel = nil
        feedbackTick = 0
        course = []
        destination = nil
        harbor.steer(to: nil)
        flash.removeAll()
        if mode == .echo {
            song.start(UInt64(rng.unit() * 100_000_000) + 1)
        }
        if mode == .stars {
            harbor.spawn(0, V(-0.53, 0.02), pond)
            course = [
                V(-0.175, -0.17), V(0.23, -0.255), V(0.556, 0.02), V(0.28, 0.258), V(-0.04, 0),
                V(-0.29, 0.27), V(-0.564, -0.03),
            ]
        }
        if mode == .hoops {
            if !harbor.toys.contains(where: { $0.kind == 2 }) { harbor.spawn(2, V(0.36, -0.16), pond) }
            let x: Float = (harbor.toys.first(where: { $0.kind == 2 })?.p.x ?? 0) > 0 ? -1 : 1
            course = [V(0.14 * x, 0.04), V(-0.29 * x, 0.175), V(0.054 * x, -0.21)]
        }
        target = course.first
        if let p = target { pond.onSound?("chime", p, 0.45) }
    }
    func steer(_ p: V, _ harbor: Harbor) {
        let dest = simd_clamp(p, -V(0.67, 0.37), V(0.67, 0.37))
        destination = dest
        harbor.steer(to: dest)
        if mode == .stars { started = true }
    }
    func release(_ id: Int, _ harbor: Harbor, tap: Bool) {
        guard !tap, mode == .hoops, active,
            let ball = harbor.toys.first(where: { $0.id == id && $0.kind == 2 })
        else { return }
        feedbackTick = 0
        throwsTaken += 1
        armedBall = id
        airborneTravel = ball.p
    }
    func landed(_ toy: Toy, _ pond: Pond) {
        guard mode == .hoops, let q = target, armedBall == toy.id, let p = airborneTravel else { return }
        armedBall = nil
        if distance(toy.p, q) < 0.098 && distance(toy.p, p) > 0.05 {
            collect(pond)
        } else if distance(toy.p, p) <= 0.05 {
            tell("Give the ball a flick before letting go")
        } else if distance(toy.p, q) < 0.18 {
            tell("Off the rim! Try again")
        } else {
            tell("Aim the dotted landing circle for the ring")
        }
    }
    func tell(_ text: String) {
        notice = text
        feedbackTick = 180
    }
    private func collect(_ pond: Pond) {
        guard let p = target else { return }
        score += 1
        target = score < course.count ? course[score] : nil
        pond.impulse(p, 0.76)
        pond.onSound?(complete ? "victory" : "star", p, 0.88)
        burst(p, complete ? 100 : 38, complete ? 0.78 : 0.43)
        if complete {
            let value = mode == .stars ? clock : throwsTaken
            best[mode] = min(best[mode] ?? Int.max, value)
            rounds += 1
            pond.shed(p)
        }
        feedbackTick = 0
    }
    func note(_ i: Int, _ pond: Pond) {
        guard mode == .echo else { return }
        let result = song.tap(i, pond, &flash, &rng)
        guard result != .busy else { return }
        let p = song.bells[i].p
        switch result {
        case .missed: tell("Listen again")
        case .verse, .victory:
            score += 1
            burst(p, complete ? 110 : 44, 0.6)
            if complete {
                best[.echo] = min(best[.echo] ?? Int.max, song.misses)
                pond.onSound?("victory", p, 0.8)
                pond.shed(p)
                rounds += 1
            }
        default: break
        }
    }
    func touch(_ toy: Toy) {
        flash[toy.id] = 1
        if mode == .hoops && toy.kind == 2 {
            tell("Hold the ball still for a moment to aim")
            return
        }
        switch toy.kind {
        case 0: tell("Arrow keys to drive    ·    Shift to boost    ·    B for horn")
        case 1: tell("Sound the horn to call your ducks")
        case 2: tell("Flick the ball    ·    J starts Pond toss")
        default: tell("Move the bell across the pond to change its pitch")
        }
    }

    private struct Burst {
        var p: V, v: V, height: Float, dz: Float, age: Float, tint: Q
    }
    private func burst(_ p: V, _ count: Int, _ speed: Float) {
        let colors = [Q(1, 0.58, 0.065, 1), Q(1, 0.22, 0.1, 1), Q(0.17, 0.94, 0.91, 1), Q(1, 0.95, 0.63, 1)]
        for i in 0..<count {
            let a = 2 * Float.pi * rng.unit()
            let v = V(cos(a), sin(a)) * speed * (0.23 + 0.75 * rng.unit())
            fireworks.append(
                Burst(p: p, v: v, height: 0.038, dz: 0.31 + rng.unit() * 0.71, age: 0, tint: colors[i % 4]))
        }
    }
    func step(_ pond: Pond, _ harbor: Harbor, _ garden: Garden) {
        feedbackTick = max(0, feedbackTick - 1)
        steam = (steam + (0.66 + min(1, length(harbor.boat.v) * 2.2) * 0.12) / 120).truncatingRemainder(
            dividingBy: 1)
        for (id, amount) in flash { flash[id] = amount > 0.023 ? amount - 0.023 : nil }
        if mode == .echo { song.step(pond, &flash) }
        if length_squared(harbor.drive) > 0 {
            destination = nil
            started = true
        }
        if let q = destination, distance(harbor.boat.p, q) < 0.06 { destination = nil }
        if mode == .stars, let q = target, started {
            clock += 1
            let bow = harbor.boat.p + harbor.boat.forward * 0.072
            if distance(harbor.boat.p, q) < 0.096 || distance(bow, q) < 0.076 {
                collect(pond)
                if complete {
                    harbor.steer(to: nil)
                    destination = nil
                }
            }
        }
        if garden.blooms != previousBlooms {
            previousBlooms = garden.blooms
            if let circle = garden.lastBloom, mode == .free {
                let nearby = harbor.toys.contains {
                    $0.kind == 1 && distance($0.p, circle.0) < circle.1 + 0.015
                }
                if nearby {
                    harbor.spawn(1, circle.0 + V(0.115, 0), pond)
                    burst(circle.0, 32, 0.29)
                    tell("A new duck hatched!")
                }
            }
        }
        for i in fireworks.indices {
            var f = fireworks[i]
            f.height += f.dz / 120
            f.dz -= 2.3 / 120
            f.age += 1 / 120
            f.p += f.v / 120
            f.v *= 0.993
            fireworks[i] = f
        }
        fireworks.removeAll { $0.height < 0 }
    }

    // Particles use the same projection as the 3D objects. A whole batch is
    // generated from the simulation clock, including the engine's steam trail.
    func marks(_ pond: Pond, _ harbor: Harbor, _ tilt: Float, above: Bool) -> [Q] {
        let t = pond.t
        let angle = tan(tilt)
        var list = [Q]()
        func mark(_ p: V, _ r: Float, _ shape: Float, _ color: Q) {
            list.append(Q(p.x, p.y, r, shape))
            list.append(color)
        }
        let boat = harbor.boat
        let speed = length(boat.v)
        let forward = boat.forward
        let normal = V(-forward.y, forward.x)
        if above {
            if mode != .echo {
                let chimney = boat.p - forward * 0.054 - V(0, (boat.z + 0.12) * angle)
                let power = min(1, speed * 2.2)
                for j in 0..<7 {
                    let age = (steam + Float(j) / 7).truncatingRemainder(dividingBy: 1)
                    let p =
                        chimney - boat.v * (age * 0.084)
                        + V(0.045 * age + 0.008 * sin(t * 4 + age * 5), -0.072 * age)
                    mark(p, 0.011 + 0.029 * age, 3, Q(0.95, 0.97, 0.99, (1 - age) * (0.29 + 0.31 * power)))
                }
            }
            for f in fireworks {
                mark(f.p - V(0, f.height * angle), 0.007, 4, f.tint)
            }
            return list
        }
        if mode == .echo {
            for t in song.bells {
                let amount = flash[t.id] ?? 0
                let light = Q(1, 0.85, 0.38, amount)
                mark(t.p, 0.17, 5, Q(0.99, 0.94, 0.67, 0.22))
                if amount > 0 {
                    mark(t.p, 0.48 - 0.24 * amount, 5, light)
                    mark(t.p, 0.285, 0, light)
                }
            }
            return list
        }
        if let p = target {
            mark(p, mode == .stars ? 0.12 : 0.17, 5, Q(1, 0.80, 0.25, 0.49 + 0.19 * sin(5 * t)))
            if mode == .stars {
                let d = p - boat.p
                for i in 1..<12 {
                    let fraction = Float(i) / 12
                    if length(d) * fraction > 0.13 && length(d) * (1 - fraction) > 0.09 {
                        mark(
                            boat.p + d * fraction, 0.012, 0,
                            Q(1, 0.73, 0.14, 0.62 + 0.25 * cos(7 * t - 12 * fraction)))
                    }
                }
            }
        }
        if let p = destination, mode != .stars { mark(p, 0.044, 5, Q(1, 0.89, 0.5, 0.84)) }
        if let p = harbor.landing, let id = harbor.held,
            let toy = harbor.toys.first(where: { $0.id == id }), toy.kind == 2
        {
            let inside =
                mode == .hoops && target.map { distance($0, p) < 0.098 && distance(p, toy.p) > 0.05 } == true
            mark(p, 0.081, 5, inside ? Q(0.41, 1, 0.22, 1) : Q(0.92, 1, 0.95, 0.93))
            for i in 1..<10 {
                let f = Float(i) / 10
                let h = toy.z * (1 - f) + f * (1 - f) * (0.31 + distance(toy.p, p) * 0.4)
                mark(toy.p + (p - toy.p) * f - V(0, h * angle), 0.009, 0, Q(0.7, 1, 1, 0.79))
            }
        }
        if speed > 0.063 && boat.z < 0.02 {
            for j in 0..<56 {
                let a = (t * 1.83 + Float(j) / 56).truncatingRemainder(dividingBy: 1)
                let s: Float = j % 2 == 0 ? -1 : 1
                let q =
                    boat.p - forward * (0.077 + speed * a * 0.38) + normal
                    * (s * (0.021 + a * 0.055 + 0.01 * sin(Float(j) * 48)))
                let tint = harbor.boosting ? Q(0.41, 0.93, 1, 0.86) : Q(0.92, 1, 0.96, 0.62)
                mark(q, 0.006 + 0.01 * a, 3, Q(tint.x, tint.y, tint.z, tint.w * (1 - a) * min(1, speed * 3)))
            }
        }
        return list
    }
}
