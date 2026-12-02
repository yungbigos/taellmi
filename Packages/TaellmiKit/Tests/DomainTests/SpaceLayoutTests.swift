import Domain
import Testing

@Suite("Positions in space: one globe per constellation")
struct SpaceLayoutTests {
    private let rule = exampleLayoutRule

    private let isar = ["isar", "flaucher", "lea", "baden", "sommer"]
    private let work = ["büro", "kim", "projekt"]

    private func layout(_ groups: [[String]], links: [SpaceLink]) -> SpaceMap {
        SpaceLayout.layout(groups: groups.map { $0.map { member($0) } }, links: links, rule: rule)
    }

    @Test("every word of a constellation sits on its globe's surface")
    func onSurface() throws {
        let map = layout([isar, work], links: cliqueLinks(isar) + cliqueLinks(work))

        #expect(map.globes.count == 2)
        for globe in map.globes {
            for word in globe.members {
                let position = try #require(map.positions[word.conceptID])
                #expect(abs(distance(position, globe.centre) - globe.radius) < 1e-6)
            }
        }
    }

    @Test("a globe's size follows how many words it holds")
    func size() throws {
        let map = layout([isar, work], links: cliqueLinks(isar) + cliqueLinks(work))

        let big = try #require(map.globes.first { $0.members.count == 5 })
        let small = try #require(map.globes.first { $0.members.count == 3 })
        #expect(abs(big.radius - (5.5 + 2.4 * Double(5).squareRoot())) < 1e-9)
        #expect(abs(small.radius - (5.5 + 2.4 * Double(3).squareRoot())) < 1e-9)
    }

    @Test("globes keep their distance from each other")
    func noOverlap() {
        let groups = (0..<6).map { g in (0..<(g + 2)).map { "g\(g)w\($0)" } }
        let map = layout(groups, links: groups.flatMap { cliqueLinks($0) })

        for (i, a) in map.globes.enumerated() {
            for b in map.globes[(i + 1)...] {
                #expect(distance(a.centre, b.centre) >= a.radius + b.radius + rule.globeGap * 0.9)
            }
        }
    }

    @Test("globes that share links end up side by side")
    func linkedGlobesMeet() throws {
        let groups = (0..<5).map { g in (0..<3).map { "g\(g)w\($0)" } }
        let links =
            groups.flatMap { cliqueLinks($0) } + [spaceLink("g0w0", "g4w0", 0.9), spaceLink("g0w1", "g4w1", 0.9)]
        let map = layout(groups, links: links)

        let first = try #require(map.globes.first { $0.members.contains(member("g0w0")) })
        let others = map.globes.filter { $0.id != first.id }
        let nearest = try #require(others.min { distance($0.centre, first.centre) < distance($1.centre, first.centre) })
        #expect(nearest.members.contains(member("g4w0")))
    }

    @Test("a concept on its own is not a globe: it floats outside every globe")
    func loneWords() throws {
        let map = layout([isar, work, ["steuer"], ["zahnarzt"]], links: cliqueLinks(isar) + cliqueLinks(work))

        #expect(map.globes.count == 2)
        let outermost = map.globes.map { length($0.centre) + $0.radius }.max() ?? 0
        for lone in ["steuer", "zahnarzt"] {
            let position = try #require(map.positions[lone])
            #expect(length(position) > outermost)
        }
        let steuer = try #require(map.positions["steuer"])
        let zahnarzt = try #require(map.positions["zahnarzt"])
        #expect(distance(steuer, zahnarzt) >= rule.loneGap * 0.9)
    }

    @Test("linked words sit nearer each other on their globe than unlinked ones")
    func linkedWordsClose() throws {
        // One globe holding two tight halves with a single weak link between them.
        let left = ["a1", "a2", "a3", "a4", "a5", "a6"]
        let right = ["b1", "b2", "b3", "b4", "b5", "b6"]
        let links = cliqueLinks(left) + cliqueLinks(right) + [spaceLink("a1", "b1", 0.1)]
        let map = layout([left + right], links: links)

        func mean(_ pairs: [(String, String)]) throws -> Double {
            try pairs.map { try distance(#require(map.positions[$0.0]), #require(map.positions[$0.1])) }
                .reduce(0, +) / Double(pairs.count)
        }
        let within = try mean(
            left.indices.flatMap { i in left[(i + 1)...].map { (left[i], $0) } }
                + right.indices.flatMap { i in right[(i + 1)...].map { (right[i], $0) } })
        let across = try mean(left.flatMap { a in right.map { (a, $0) } })
        #expect(within < across * 0.8)
    }

    @Test("the same constellations always give the same places")
    func deterministic() {
        let first = layout([isar, work, ["steuer"]], links: cliqueLinks(isar) + cliqueLinks(work))
        let again = layout([isar, work, ["steuer"]], links: (cliqueLinks(isar) + cliqueLinks(work)).reversed())
        #expect(first == again)
    }

    @Test("progress climbs to the end")
    func progress() {
        var seen: [Double] = []
        _ = SpaceLayout.layout(
            groups: [isar.map { member($0) }, work.map { member($0) }], links: cliqueLinks(isar), rule: rule,
            progress: { seen.append($0) })
        #expect(seen == seen.sorted())
        #expect(seen.last == 1)
    }
}
