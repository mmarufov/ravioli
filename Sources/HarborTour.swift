import Foundation
import simd

/// Deterministic performance with the same fixed steps, grip prediction
/// and steering controller as the window. No prerecorded transforms.
final class HarborTour {
    private var origin = V.zero, stroke = V.zero
    private var wait = 0, dragFrame = 0
    private var previous = ""
    func run(_ frame: Int, _ e: Engine) {
        let h = e.harbor
        let p = e.pond
        let play = e.play
        switch frame {
        case 18:
            h.horn(p)
            e.goalZoom = 1.52
            e.goalCenter = V(-0.27, 0.014)
            e.goalTilt = 0.91
        case 50:
            h.spawn(1, V(-0.68, 0.24), p)
        case 81:
            h.drive = V(0, 1)
        case 90..<181:
            e.goalCenter = V(h.boat.p.x, 0.01)
            if frame == 108 { h.boost = true }
            if frame == 134 { h.drive = V(-0.53, 1) }
            if frame == 153 {
                h.boost = false
                h.drive = V(-0.51, 0.47)
            }
        case 181:
            e.goalTilt = 0.65
            e.goalCenter = .zero
            e.goalZoom = 1
            h.drive = .zero
        case 227:
            e.start(.stars)
        case 253..<713:
            if let q = play.target, q != play.destination {
                play.steer(q, h)
                h.boost = play.score == 1 || play.score == 5
            }
        case 713:
            h.boost = false
            e.start(.hoops)
            wait = 34
        case 714..<1200:
            if wait > 0 {
                wait -= 1
                break
            }
            guard let q = play.target, let t = h.toys.first(where: { $0.kind == 2 }) else { break }
            if h.held == nil {
                h.press(t.id, t.p)
                origin = t.p
                stroke = normalize(q - origin) * min(0.72, max(0.29, distance(q, origin) * 0.84))
                dragFrame = 0
                wait = 15
            } else if play.score == 1 && play.throwsTaken == 1 {
                dragFrame += 1
                if dragFrame > 13 {
                    let progress = min(1, Float(dragFrame - 13) / 29)
                    let u = progress * progress * (3 - 2 * progress)
                    h.aimBall(at: origin + (q - origin) * u)
                }
                if dragFrame == 55 {
                    play.release(t.id, h, tap: false)
                    h.release(p, tap: false)
                    wait = 68
                }
            } else {
                dragFrame += 1
                h.drag(origin + stroke * (Float(dragFrame) / 60))
                if distance(h.landing!, q) < 0.035 || dragFrame >= 82 {
                    play.release(t.id, h, tap: false)
                    h.release(p, tap: false)
                    wait = 68
                }
            }
        case 1200:
            h.cancel()
            e.start(.echo)
            p.duskTarget = 1
        case 1201..<1980:
            let song = play.song
            if !song.listening && !song.complete {
                if wait > 0 {
                    wait -= 1
                    break
                }
                play.note(song.sequence[song.cursor], p)
                wait = 22
            } else {
                wait = 7
            }
        case 1980:
            e.start(.free)
            h.horn(p)
            p.lantern(V(-0.27, -0.21))
        case 2010: p.lantern(V(0.38, 0.08))
        case 2040: p.lantern(V(0, -0.26))
        case 2060: p.press(V(0.18, 0))
        case 2061..<2165:
            let a = Float(frame - 2060) * 0.069
            p.drag(V(cos(a), sin(a)) * 0.18)
        case 2165: p.release()
        case 2220:
            h.horn(p)
            play.steer(V(0.47, 0.04), h)
            p.rainTarget = 1
        case 2280: e.goalZoom = 1.28
        default: break
        }
        let info = "\(play.mode.rawValue) \(play.score) / \(play.throwsTaken) \(play.complete)"
        if previous != info {
            previous = info
            fputs("Frame \(frame)  \(info)\n", stderr)
        }
    }
}
