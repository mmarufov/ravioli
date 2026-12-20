import Foundation
import simd

// Replay the Engine.step order without a Metal device or audio hardware.
// swiftc -O -whole-module-optimization Sources/{Pond,Harbor,Koi,Garden,BellSong,Play}.swift Tests/PlayTests.swift -o .context/tmp/play-tests
private final class Course {
    let harbor = Harbor()
    let garden = Garden()
    let school = School()
    let pond = Pond()
    let play = Play()
    var hits = [V]()

    init() {
        harbor.onLand = { [weak self] toy in
            guard let self else { return }
            if toy.kind == 2 { hits.append(toy.p) }
            play.landed(toy, pond)
        }
        pond.onSound = { [weak self] sound, p, energy in
            self?.garden.event(sound, p, energy)
        }
    }
    func step(_ n: Int) {
        for _ in 0..<n {
            pond.step()
            if play.mode != .echo { harbor.step(pond) }
            school.step(pond)
            garden.step(pond, school, 1)
            play.step(pond, harbor, garden)
        }
    }
    func start(_ activity: Activity) {
        play.start(activity, pond, harbor)
    }
}

private func collectStars(_ c: Course) {
    c.start(.stars)
    c.step(48)
    precondition(c.play.clock == 0, "timer started before steering")
    for i in 0..<7 {
        let q = c.play.target!
        c.play.steer(q, c.harbor)
        var tick = 0
        while c.play.score == i && tick < 600 {
            c.step(2)
            tick += 2
        }
        precondition(c.play.score == i + 1, "boat missed star \(i+1)")
    }
    precondition(c.play.complete && c.play.best[.stars] == c.play.clock)
    print("Star run 7/7, \(c.play.clock) simulation ticks")
}

// Use only the public grip, drag and release actions. Aim by reading the
// same dotted landing preview that a player sees. Interceptions are allowed.
private func toss(_ c: Course) {
    let h = c.harbor
    c.start(.hoops)
    c.step(120)
    var attempts = 0
    while let q = c.play.target, attempts < 6 {
        let ball = h.toys.first { $0.kind == 2 }!
        let dir = normalize(q - ball.p)
        let speed = min(0.72, max(0.29, distance(q, ball.p) * 0.84))
        h.press(ball.id, ball.p)
        c.step(30)
        for frame in 1...120 {
            h.drag(ball.p + dir * speed * (Float(frame) / 60))
            c.step(2)
            if distance(h.landing!, q) < 0.03 { break }
        }
        let predicted = h.landing!
        let prior = c.play.score
        let count = c.hits.count
        c.play.release(ball.id, h, tap: false)
        h.release(c.pond, tap: false)
        c.step(180)
        attempts += 1
        precondition(c.hits.count == count + 1 && c.play.throwsTaken == attempts)
        let landed = c.hits.last!
        if c.play.score > prior {
            precondition(c.play.score == prior + 1 && distance(landed, q) < 0.098)
        }
        print(
            "throw \(attempts), target error \(distance(landed,q)), preview error \(distance(predicted,landed)), score \(c.play.score)"
        )
    }
    precondition(c.play.complete && c.play.score == 3 && c.play.best[.hoops] == attempts)
}

private func shortRelease() {
    let c = Course()
    c.start(.hoops)
    let ball = c.harbor.toys.first { $0.kind == 2 }!
    let q = c.play.target!
    c.harbor.press(ball.id, ball.p)
    c.harbor.drag(q)
    c.step(100)
    c.play.release(ball.id, c.harbor, tap: false)
    c.harbor.release(c.pond, tap: false)
    c.step(120)
    precondition(
        c.play.score == 0 && c.play.throwsTaken == 1, "placing a ball scored without a flick")
}

private func hatch() {
    let c = Course()
    c.start(.free)
    let center = c.harbor.toys.first { $0.kind == 1 }!.p
    let start = center - V(0.137, 0)
    precondition(c.harbor.pick(start) == nil && c.pond.pick(start) == nil)
    c.pond.press(start)
    for i in 1...90 {
        let a = Float(i) * 2 * Float.pi / 90
        c.pond.drag(center - 0.137 * V(cos(a), sin(a)))
        c.step(2)
    }
    c.pond.release()
    c.step(120)
    let ducks = c.harbor.toys.filter { $0.kind == 1 }
    precondition(c.garden.blooms == 1 && ducks.count == 2)
    print("one circle, one bloom, one hatch")
}

private func aimedThrow() {
    let c = Course()
    c.start(.hoops)
    let ball = c.harbor.toys[2]
    c.harbor.press(ball.id, ball.p)
    c.step(60)
    c.harbor.aimBall(at: c.play.target!)
    let preview = c.harbor.landing!
    precondition(distance(preview, c.play.target!) < 0.012)
    c.play.release(ball.id, c.harbor, tap: false)
    c.harbor.release(c.pond, tap: false)
    c.step(100)
    precondition(c.harbor.aimPoint == nil && c.play.score == 1 && distance(preview, c.hits[0]) < 0.001)
    print("Hold to aim, launch and score passed")
}

private func listenAndRepeat() {
    let c = Course()
    var notes = [Int]()
    c.pond.onSound = { name, _, _ in
        if name.hasPrefix("note") { notes.append(name.last!.wholeNumberValue!) }
    }
    c.start(.echo)
    let song = c.play.song
    let initial = song.sequence
    c.play.note(1, c.pond)
    precondition(song.cursor == 0 && song.misses == 0 && notes.isEmpty)
    c.step(279)
    precondition(notes == initial && !song.listening)
    c.play.note((initial[0] + 1) % 4, c.pond)
    precondition(song.misses == 1 && song.listening)
    for count in 3...5 {
        notes = []
        c.step(400)
        precondition(notes == song.sequence && notes.count == count)
        let heard = notes
        for n in heard { c.play.note(n, c.pond) }
        precondition(c.play.score == count - 2 && notes == heard + heard)
    }
    precondition(c.play.complete && c.play.best[.echo] == 1)
    c.start(.echo)
    precondition(song.sequence != initial && !c.play.complete && song.misses == 0)
    c.start(.free)
    precondition(c.play.visibleToys(c.harbor).map(\.id) == [0, 1, 2, 3])
    print("Bell song 3/3, wrong note replay, new melody, harbor restoration")
}

@main struct PlayTests {
    static func main() {
        let journey = Course()
        collectStars(journey)
        toss(journey)
        toss(Course())
        shortRelease()
        hatch()
        listenAndRepeat()
        aimedThrow()
        print("Play tests passed")
    }
}
