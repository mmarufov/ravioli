import Foundation
import simd

// swiftc -O Sources/Pond.swift Sources/Koi.swift Tests/KoiTests.swift -o .context/tmp/koi-tests
// .context/tmp/koi-tests
@main struct KoiTests {
    static func main() {
        feeding()
        startle()
        endurance()
    }

    static func feeding() {
        for point in [V.zero, V(0.68, -0.36), V(-0.75, 0.34)] {
            let fish = School()
            let water = Pond()
            var bites = [V]()
            water.onSound = { name, position, _ in
                if name == "eat" { bites.append(position) }
            }
            fish.feed(point)
            precondition(fish.food.count == 4)
            var ticks = 0
            while ticks < 120 * 15 && !fish.food.isEmpty {
                water.step()
                fish.step(water)
                ticks += 1
            }
            print("feed", point, "bites", bites.count, "ticks", ticks)
            precondition(fish.food.isEmpty && bites.count == 4)
            precondition(bites.allSatisfy { distance($0, point) < 0.10 })
            precondition(water.field.contains { abs($0) > 0.02 }, "no surface response to the last bite")
        }
    }

    static func startle() {
        let fish = School()
        let water = Pond()
        let before = fish.fish[0]
        water.press(before.nose)
        for _ in 0..<12 {
            water.step()
            fish.step(water)
        }
        precondition(fish.fish[0].alarm == 0, "a stationary feeding tap should not scatter the school")
        water.drag(before.nose + V(0.035, 0.02))
        for _ in 0..<15 {
            water.step()
            fish.step(water)
        }
        water.release()
        let startled = fish.fish[0]
        precondition(startled.alarm > 0.6 && startled.depth > before.depth)
        for _ in 0..<360 {
            water.step()
            fish.step(water)
        }
        precondition(fish.fish[0].alarm < 0.001)
        print("startle depth", before.depth, "to", startled.depth, "alarm after 3s", fish.fish[0].alarm)
    }

    static func endurance() {
        let fish = School()
        let water = Pond()
        var worst: Float = 0
        var maxPellets = 0
        for i in 0..<(120 * 32) {
            if i < 600 && i % 8 == 0 { fish.feed(V(1.2 * sin(Float(i)), 0.7 * cos(Float(i) * 0.128))) }
            water.step()
            fish.step(water)
            maxPellets = max(maxPellets, fish.food.count)
            for f in fish.fish {
                precondition(abs(f.nose.x) < 0.90 && abs(f.nose.y) < 0.50)
                precondition((0...1).contains(f.depth))
                let chain = f.spine()
                precondition(chain.count == 33)
                for (a, b) in zip(chain, chain.dropFirst()) {
                    let actual = length(V(a.x - b.x, a.y - b.y))
                    precondition(actual.isFinite)
                    worst = max(worst, abs(actual - f.size / 32))
                }
            }
        }
        precondition(maxPellets == 24 && fish.food.isEmpty)
        precondition(worst < 1e-6)
        print("32s, peak pellets", maxPellets, "max spine segment length error", worst)
    }
}
