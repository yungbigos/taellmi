import Domain
import Testing

@Suite("Links between concepts that came up in the same thought")
struct SpaceLinksTests {
    private let everyLink = SpaceLinkRule(linksPerConcept: 8, minStrength: 0, minSharedThoughts: 1)

    private func pairs(_ links: [SpaceLink]) -> [String] {
        links.map { "\($0.a)–\($0.b)" }.sorted()
    }

    @Test(
        "two concepts in the same thought are linked; strength is shared thoughts relative to how often each comes up")
    func strength() throws {
        let thoughts: [Set<String>] = [["kim", "isar"], ["kim", "isar"], ["kim"], ["isar", "flaucher"]]

        let links = SpaceLinks.links(thoughts: thoughts, rule: everyLink)

        #expect(pairs(links) == ["flaucher–isar", "isar–kim"])
        let kimIsar = try #require(links.first { $0.a == "isar" && $0.b == "kim" })
        #expect(kimIsar.sharedThoughts == 2)
        #expect(abs(kimIsar.strength - 2 / 3) < 1e-9)
        let isarFlaucher = try #require(links.first { $0.a == "flaucher" })
        #expect(isarFlaucher.sharedThoughts == 1)
        #expect(abs(isarFlaucher.strength - 1 / Double(3).squareRoot()) < 1e-9)
    }

    @Test("a link is kept when it is among the strongest of either concept")
    func strongestPerConcept() {
        // a–b and c–d share two thoughts each; a–c shares one and is nobody's strongest.
        let thoughts: [Set<String>] = [["a", "b"], ["a", "b"], ["a", "c"], ["c", "d"], ["c", "d"]]
        let rule = SpaceLinkRule(linksPerConcept: 1, minStrength: 0, minSharedThoughts: 1)

        #expect(pairs(SpaceLinks.links(thoughts: thoughts, rule: rule)) == ["a–b", "c–d"])
    }

    @Test("a link weaker than the minimum strength is dropped")
    func minimumStrength() {
        // Both come up in 20 thoughts and share one: 1/20 = 0.05.
        var thoughts: [Set<String>] = [["kim", "arbeit"]]
        thoughts += Array(repeating: ["kim"], count: 19)
        thoughts += Array(repeating: ["arbeit"], count: 19)
        let rule = SpaceLinkRule(linksPerConcept: 8, minStrength: 0.06, minSharedThoughts: 1)

        #expect(SpaceLinks.links(thoughts: thoughts, rule: rule).isEmpty)
    }

    @Test("pairs sharing fewer thoughts than the rule asks for are not linked")
    func minimumShared() {
        let thoughts: [Set<String>] = [["kim", "isar"], ["kim", "isar"], ["kim", "lea"]]
        let rule = SpaceLinkRule(linksPerConcept: 8, minStrength: 0, minSharedThoughts: 2)

        #expect(pairs(SpaceLinks.links(thoughts: thoughts, rule: rule)) == ["isar–kim"])
    }

    @Test(
        "a young archive links concepts that share one thought; from the threshold on it takes two",
        arguments: [(0, 1), (299, 1), (300, 2), (5000, 2)])
    func smallArchiveRule(thoughtsWithConcepts: Int, expected: Int) {
        let rule = SpaceLinkRule(
            linksPerConcept: 8, minStrength: 0.06, thoughtsWithConcepts: thoughtsWithConcepts,
            smallArchiveThoughts: 300, minSharedThoughtsSmall: 1, minSharedThoughts: 2)
        #expect(rule.minSharedThoughts == expected)
    }

    @Test("the rule names itself with its numbers, so stored links say how they were made")
    func method() {
        let rule = SpaceLinkRule(linksPerConcept: 8, minStrength: 0.06, minSharedThoughts: 1)
        #expect(rule.method == "co_occurs@1(keep=8,min_strength=0.06,min_shared=1)")
    }

    @Test("counts how many thoughts mention each concept")
    func counts() {
        let thoughts: [Set<String>] = [["kim", "isar"], ["kim"], []]
        #expect(SpaceLinks.thoughtCounts(thoughts) == ["kim": 2, "isar": 1])
    }
}
