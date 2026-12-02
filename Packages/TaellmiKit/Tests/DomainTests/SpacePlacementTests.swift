import Domain
import Testing

@Suite("Between rebuilds: new words settle, nothing else moves")
struct SpacePlacementTests {
    private let rule = exampleLayoutRule
    private let isar = ["isar", "flaucher", "lea", "baden"]
    private let work = ["büro", "kim", "projekt"]

    /// A built space: the two globes and the lone word "steuer".
    private func built() -> SpaceMap {
        SpaceLayout.layout(
            groups: [isar.map { member($0) }, work.map { member($0) }, [member("steuer")]],
            links: cliqueLinks(isar) + cliqueLinks(work), rule: rule)
    }

    private func counts(_ extra: [String: Int] = [:]) -> [String: Int] {
        var counts = Dictionary(uniqueKeysWithValues: (isar + work + ["steuer"]).map { ($0, 2) })
        counts.merge(extra) { $1 }
        return counts
    }

    private func globe(of concept: String, in map: SpaceMap) -> SpaceGlobe? {
        map.globes.first { $0.members.contains { $0.conceptID == concept } }
    }

    @Test("a new concept joins the globe of the concept it shares the most thoughts with; nothing else moves")
    func joinsStrongest() throws {
        let before = built()
        var map = before
        let links =
            cliqueLinks(isar) + cliqueLinks(work)
            + [spaceLink("kim", "schwimmen", 0.4, shared: 1), spaceLink("lea", "schwimmen", 0.6, shared: 3)]

        let settled = SpacePlacement.settle(&map, thoughtCounts: counts(["schwimmen": 3]), links: links, rule: rule)

        #expect(settled.map(\.conceptID) == ["schwimmen"])
        let lake = try #require(globe(of: "lea", in: map))
        #expect(settled.first?.globeID == lake.id)
        #expect(globe(of: "schwimmen", in: map)?.id == lake.id)
        let position = try #require(map.positions["schwimmen"])
        #expect(abs(distance(position, lake.centre) - lake.radius) < 1e-6)
        for (concept, place) in before.positions { #expect(map.positions[concept] == place) }
        #expect(map.globes.map(\.centre) == before.globes.map(\.centre))
        #expect(map.globes.map(\.radius) == before.globes.map(\.radius))
    }

    @Test("a new word on a globe settles near the words it is linked to")
    func settlesNearLinks() throws {
        var map = built()
        let links = cliqueLinks(isar) + cliqueLinks(work) + [spaceLink("lea", "schwimmen", 0.9, shared: 3)]

        _ = SpacePlacement.settle(&map, thoughtCounts: counts(["schwimmen": 3]), links: links, rule: rule)

        let position = try #require(map.positions["schwimmen"])
        let toLea = distance(position, try #require(map.positions["lea"]))
        let others = try ["isar", "flaucher", "baden"].map { distance(position, try #require(map.positions[$0])) }
        #expect(toLea < others.reduce(0, +) / Double(others.count))
    }

    @Test("a new concept without links floats on its own outside the globes, clear of the other words")
    func floats() throws {
        let before = built()
        var map = before

        let settled = SpacePlacement.settle(
            &map, thoughtCounts: counts(["zahnarzt": 1, "umzug": 1]), links: cliqueLinks(isar) + cliqueLinks(work),
            rule: rule)

        #expect(Set(settled.map(\.conceptID)) == ["zahnarzt", "umzug"])
        #expect(settled.allSatisfy { $0.globeID == nil })
        #expect(map.globes == before.globes)
        let outermost = map.globes.map { length($0.centre) + $0.radius }.max() ?? 0
        for concept in ["zahnarzt", "umzug"] {
            let position = try #require(map.positions[concept])
            #expect(length(position) > outermost)
            for (other, place) in map.positions where other != concept {
                #expect(distance(position, place) > 1, "\(concept) lands on \(other)")
            }
        }
    }

    @Test("a word floating on its own joins a globe once it gets a link")
    func loneJoins() throws {
        var map = built()
        let links = cliqueLinks(isar) + cliqueLinks(work) + [spaceLink("steuer", "büro", 0.7, shared: 2)]

        let settled = SpacePlacement.settle(&map, thoughtCounts: counts(), links: links, rule: rule)

        #expect(settled.map(\.conceptID) == ["steuer"])
        #expect(globe(of: "steuer", in: map)?.id == globe(of: "büro", in: map)?.id)
    }

    @Test("a newcomer linked only to another newcomer follows it onto its globe")
    func chain() throws {
        var map = built()
        // "umzug" comes up more often, so it is looked at first, before "kiste" has joined.
        let links =
            cliqueLinks(isar) + cliqueLinks(work)
            + [spaceLink("büro", "kiste", 0.7, shared: 2), spaceLink("kiste", "umzug", 0.5, shared: 1)]

        let settled = SpacePlacement.settle(
            &map, thoughtCounts: counts(["umzug": 5, "kiste": 1]), links: links, rule: rule)

        #expect(Set(settled.map(\.conceptID)) == ["kiste", "umzug"])
        let office = try #require(globe(of: "büro", in: map))
        #expect(globe(of: "umzug", in: map)?.id == office.id)
    }

    @Test("a newcomer follows the newcomer it shares the most thoughts with, even when it is looked at first")
    func followsStrongest() throws {
        var map = built()
        // "umzug" shares five thoughts with newcomer "kiste" and one with "kim"; "kiste" belongs with "lea".
        let links =
            cliqueLinks(isar) + cliqueLinks(work)
            + [
                spaceLink("kim", "umzug", 0.2, shared: 1), spaceLink("kiste", "umzug", 0.9, shared: 5),
                spaceLink("kiste", "lea", 0.8, shared: 3),
            ]

        _ = SpacePlacement.settle(&map, thoughtCounts: counts(["umzug": 6, "kiste": 5]), links: links, rule: rule)

        let lake = try #require(globe(of: "lea", in: map))
        #expect(globe(of: "kiste", in: map)?.id == lake.id)
        #expect(globe(of: "umzug", in: map)?.id == lake.id)
    }

    @Test("however many words float on their own, each keeps its distance from every other word")
    func manyFloating() throws {
        var map = built()
        let newcomers = (0..<300).map { "neu\($0)" }

        _ = SpacePlacement.settle(
            &map, thoughtCounts: counts(Dictionary(uniqueKeysWithValues: newcomers.map { ($0, 1) })),
            links: cliqueLinks(isar) + cliqueLinks(work), rule: rule)

        let all = Array(map.positions)
        for concept in newcomers {
            let position = try #require(map.positions[concept])
            let nearest = all.filter { $0.key != concept }.map { distance($0.value, position) }.min() ?? .infinity
            #expect(nearest >= rule.loneGap - 1e-6, "\(concept) is \(nearest) from its nearest word")
        }
    }

    @Test("with nothing new, nothing is settled and nothing changes")
    func nothingNew() {
        let before = built()
        var map = before

        let settled = SpacePlacement.settle(
            &map, thoughtCounts: counts(), links: cliqueLinks(isar) + cliqueLinks(work), rule: rule)

        #expect(settled.isEmpty)
        #expect(map == before)
    }

    @Test("concepts that are gone leave their globe; the others stay where they are")
    func gone() {
        let before = built()
        var map = before
        var remaining = counts()
        remaining["flaucher"] = nil

        _ = SpacePlacement.settle(
            &map, thoughtCounts: remaining, links: cliqueLinks(work), rule: rule)

        #expect(map.positions["flaucher"] == nil)
        #expect(globe(of: "flaucher", in: map) == nil)
        #expect(map.positions["lea"] == before.positions["lea"])
    }
}
