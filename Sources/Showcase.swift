import Foundation
import simd

extension Engine {
    func showcase(_ n: Int) {
        let f = Float(n)
        switch n {
        case 26: feed(V(0.02, 0.02))
        case 100: magnify(0.49, at: V(0.49, 0.51))
        case 142: feed(V(-0.23, -0.12))
        case 217:
            goalZoom = 1
            goalCenter = .zero
        case 270: pond.press(pond.bodies[3].p)
        case 271..<346:
            let a = (f - 270) / 76
            pond.drag(V(-0.22 + 0.62 * a, 0.11 - 0.25 * sin(a * 3.14)))
        case 346: pond.release()
        case 394: pond.toss(V(-0.71, 0.3), V(1.41, -0.47))
        case 476: pond.shed(V(0.24, 0.14))
        case 504: pond.press(V(-0.19, 0))
        case 505..<608:
            let a = (f - 504) * 0.071
            pond.drag(V(-0.19 * cos(a), 0.19 * sin(a)))
        case 608: pond.release()
        case 644: pond.rainTarget = 1
        case 725: pond.duskTarget = 1
        case 802: pond.lantern(V(-0.32, 0.09))
        case 840: pond.lantern(V(0.26, -0.162))
        case 864: pond.rainTarget = 0
        case 900: pond.lantern(V(0.11, 0.28))
        case 953: pond.toss(V(0.68, -0.03), V(-1.27, 0.21))
        case 1001: pond.press(V(0.17, 0))
        case 1002..<1125:
            let a = (f - 1001) * 0.066
            pond.drag(V(0.17 * cos(a), 0.17 * sin(a)))
        case 1125: pond.release()
        case 1170: feed(V(-0.05, -0.054))
        case 1224: magnify(0.41, at: V(0.5, 0.5))
        case 1350:
            goalZoom = 1
            goalCenter = .zero
        default: break
        }
    }
}
