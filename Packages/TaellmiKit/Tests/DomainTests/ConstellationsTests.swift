import Domain
import Testing

@Suite("Constellations found on the links")
struct ConstellationsTests {
    private let rule = ConstellationRule(seed: 7, maxPasses: 20)

    private func link(_ a: String, _ b: String, _ strength: Double, shared: Int = 2) -> SpaceLink {
        SpaceLink(a, b, sharedThoughts: shared, strength: strength)
    }

    /// Every pair of `names` linked strongly.
    private func clique(_ names: [String], _ strength: Double = 0.8) -> [SpaceLink] {
        names.indices.flatMap { i in names[(i + 1)...].map { link(names[i], $0, strength) } }
    }

    private func sets(_ groups: [[SpaceMember]]) -> Set<Set<String>> {
        Set(groups.map { Set($0.map(\.conceptID)) })
    }

    @Test("two tight groups joined by one weak link become two constellations")
    func twoGroups() {
        let isar = ["isar", "flaucher", "lea", "baden"]
        let work = ["büro", "kim", "projekt", "meeting"]
        let links = clique(isar) + clique(work) + [link("lea", "kim", 0.1, shared: 1)]
        let counts = Dictionary(uniqueKeysWithValues: (isar + work).map { ($0, 3) })

        let groups = Constellations.find(thoughtCounts: counts, links: links, rule: rule)

        #expect(sets(groups) == [Set(isar), Set(work)])
    }

    @Test("a concept without links is a constellation of its own")
    func lone() {
        let groups = Constellations.find(
            thoughtCounts: ["kim": 2, "büro": 2, "steuer": 1], links: [link("büro", "kim", 0.9)], rule: rule)

        #expect(sets(groups) == [["kim", "büro"], ["steuer"]])
    }

    @Test("the same links always give the same constellations, in whatever order they come")
    func deterministic() {
        let names = (0..<12).map { "c\($0)" }
        var links: [SpaceLink] = []
        for i in names.indices {
            for j in names.indices where j > i && (i * 7 + j * 3) % 4 == 0 {
                links.append(link(names[i], names[j], Double((i + j) % 5 + 1) / 6))
            }
        }
        let counts = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, $0 % 4 + 1) })

        let first = Constellations.find(thoughtCounts: counts, links: links, rule: rule)
        let again = Constellations.find(thoughtCounts: counts, links: links.reversed(), rule: rule)

        #expect(first == again)
    }

    @Test("the biggest constellation comes first; inside one, the most linked and mentioned word leads")
    func order() throws {
        // A star around "lea" (mentioned most), and a smaller pair.
        let links = [
            link("isar", "lea", 0.7), link("flaucher", "lea", 0.7), link("baden", "lea", 0.7),
            link("isar", "flaucher", 0.3), link("büro", "kim", 0.9),
        ]
        let counts = ["lea": 6, "isar": 2, "flaucher": 2, "baden": 2, "büro": 1, "kim": 1]

        let groups = Constellations.find(thoughtCounts: counts, links: links, rule: rule)

        #expect(groups.count == 2)
        let first = try #require(groups.first)
        #expect(first.first?.conceptID == "lea")
        #expect(Set(first.map(\.conceptID)) == ["lea", "isar", "flaucher", "baden"])
        #expect(first.map(\.weight) == first.map(\.weight).sorted(by: >))
    }

    @Test("the rule names itself with its numbers")
    func method() {
        #expect(rule.method == "louvain@1(seed=7,passes=20)")
    }
}
