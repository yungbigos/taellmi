/// Two concepts that came up in the same thought (ADR 0017). Undirected: `a` is always the smaller id.
public struct SpaceLink: Sendable, Equatable, Hashable {
    public var a: String
    public var b: String
    /// How many thoughts mention both.
    public var sharedThoughts: Int
    /// Shared thoughts relative to how often each comes up: shared / √(thoughts(a) × thoughts(b)), 0…1.
    public var strength: Double

    public init(_ first: String, _ second: String, sharedThoughts: Int, strength: Double) {
        a = min(first, second)
        b = max(first, second)
        self.sharedThoughts = sharedThoughts
        self.strength = strength
    }

    /// The other end of the link, seen from `concept`.
    public func other(than concept: String) -> String { concept == a ? b : a }
}

/// Which pairs become links. The numbers come from config (`space.*` settings).
public struct SpaceLinkRule: Sendable, Equatable {
    /// Each concept keeps this many of its strongest links (a link stays if either end keeps it).
    public var linksPerConcept: Int
    public var minStrength: Double
    public var minSharedThoughts: Int

    public init(linksPerConcept: Int, minStrength: Double, minSharedThoughts: Int) {
        self.linksPerConcept = linksPerConcept
        self.minStrength = minStrength
        self.minSharedThoughts = minSharedThoughts
    }

    /// A young archive has few thoughts per concept, so one shared thought already makes a link; once it has
    /// `smallArchiveThoughts` thoughts with concepts, it takes `minSharedThoughts`.
    public init(
        linksPerConcept: Int, minStrength: Double, thoughtsWithConcepts: Int, smallArchiveThoughts: Int,
        minSharedThoughtsSmall: Int, minSharedThoughts: Int
    ) {
        self.init(
            linksPerConcept: linksPerConcept, minStrength: minStrength,
            minSharedThoughts: thoughtsWithConcepts < smallArchiveThoughts ? minSharedThoughtsSmall : minSharedThoughts
        )
    }

    /// Stored with every link, so it says how it was made.
    public var method: String {
        "co_occurs@1(keep=\(linksPerConcept),min_strength=\(minStrength),min_shared=\(minSharedThoughts))"
    }
}

/// Computes the links between concepts from which concepts each thought mentions.
public enum SpaceLinks {
    /// How many thoughts mention each concept.
    public static func thoughtCounts(_ thoughts: [Set<String>]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for thought in thoughts {
            for concept in thought { counts[concept, default: 0] += 1 }
        }
        return counts
    }

    /// - Parameter thoughts: the concepts each thought mentions.
    /// - Returns: the kept links, ordered by their ends.
    public static func links(thoughts: [Set<String>], rule: SpaceLinkRule) -> [SpaceLink] {
        let counts = thoughtCounts(thoughts)
        var shared: [Pair: Int] = [:]
        for thought in thoughts {
            let concepts = thought.sorted()
            for (i, first) in concepts.enumerated() {
                for second in concepts[(i + 1)...] { shared[Pair(a: first, b: second), default: 0] += 1 }
            }
        }
        let candidates = shared.compactMap { pair, count -> SpaceLink? in
            guard count >= rule.minSharedThoughts, let a = counts[pair.a], let b = counts[pair.b] else { return nil }
            return SpaceLink(
                pair.a, pair.b, sharedThoughts: count, strength: Double(count) / Double(a * b).squareRoot())
        }
        var byConcept: [String: [SpaceLink]] = [:]
        for link in candidates {
            byConcept[link.a, default: []].append(link)
            byConcept[link.b, default: []].append(link)
        }
        var kept = Set<Pair>()
        for (concept, links) in byConcept {
            let strongest = links.sorted { stronger($0, than: $1, seenFrom: concept) }.prefix(rule.linksPerConcept)
            for link in strongest { kept.insert(Pair(a: link.a, b: link.b)) }
        }
        return
            candidates
            .filter { kept.contains(Pair(a: $0.a, b: $0.b)) && $0.strength >= rule.minStrength }
            .sorted { ($0.a, $0.b) < ($1.a, $1.b) }
    }

    /// Strongest first; ties go to more shared thoughts, then to the other end's id, so the result never
    /// depends on dictionary order.
    static func stronger(_ x: SpaceLink, than y: SpaceLink, seenFrom concept: String) -> Bool {
        if x.strength != y.strength { return x.strength > y.strength }
        if x.sharedThoughts != y.sharedThoughts { return x.sharedThoughts > y.sharedThoughts }
        return x.other(than: concept) < y.other(than: concept)
    }

    private struct Pair: Hashable {
        var a: String
        var b: String
    }
}
