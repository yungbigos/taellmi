import Foundation

/// A concept in a constellation. `weight` ranks it: how strongly it is linked inside its constellation, times
/// how often it comes up. The three heaviest name the constellation (ADR 0017).
public struct SpaceMember: Sendable, Equatable, Hashable {
    public var conceptID: String
    public var weight: Double

    public init(conceptID: String, weight: Double) {
        self.conceptID = conceptID
        self.weight = weight
    }
}

/// How constellations are found. The numbers come from config (`space.*` settings).
public struct ConstellationRule: Sendable, Equatable {
    /// Seeds the order concepts are visited in, so the same links always give the same constellations.
    public var seed: UInt64
    /// Passes over all concepts at most; it stops earlier once nothing moves.
    public var maxPasses: Int

    public init(seed: UInt64, maxPasses: Int) {
        self.seed = seed
        self.maxPasses = maxPasses
    }

    /// Stored with every constellation, so it says how it was made.
    public var method: String { "louvain@1(seed=\(seed),passes=\(maxPasses))" }
}

/// Community detection on the links: one level of Louvain, moving each concept to the neighbouring group
/// that raises modularity most.
public enum Constellations {
    /// - Parameter thoughtCounts: every concept, with how many thoughts mention it. Concepts without links
    ///   end up on their own.
    /// - Returns: the constellations, the most mentioned first; inside each, the heaviest member first.
    public static func find(
        thoughtCounts: [String: Int], links: [SpaceLink], rule: ConstellationRule
    ) -> [[SpaceMember]] {
        let ids = thoughtCounts.keys.sorted()
        var neighbours: [String: [String: Double]] = [:]
        for link in links where thoughtCounts[link.a] != nil && thoughtCounts[link.b] != nil {
            neighbours[link.a, default: [:]][link.b] = link.strength
            neighbours[link.b, default: [:]][link.a] = link.strength
        }
        // Sums run in a fixed order, so the same links give the same numbers to the last bit.
        func sum(_ strengths: [String: Double], where keep: (String) -> Bool = { _ in true }) -> Double {
            strengths.keys.sorted().filter(keep).reduce(0) { $0 + (strengths[$1] ?? 0) }
        }
        let degree = Dictionary(uniqueKeysWithValues: ids.map { ($0, sum(neighbours[$0] ?? [:])) })
        let total = ids.reduce(0) { $0 + (degree[$1] ?? 0) }
        var group = Dictionary(uniqueKeysWithValues: ids.map { ($0, $0) })
        var groupDegree = degree
        var random = SplitMix64(seed: rule.seed)

        for _ in 0..<rule.maxPasses where total > 0 {
            var moved = false
            for concept in random.shuffled(ids) {
                let own = group[concept] ?? concept
                let k = degree[concept] ?? 0
                groupDegree[own, default: 0] -= k
                var towards: [String: Double] = [:]
                let near = neighbours[concept] ?? [:]
                for other in near.keys.sorted() {
                    towards[group[other] ?? other, default: 0] += near[other] ?? 0
                }
                var best = own
                var bestGain = (towards[own] ?? 0) - (groupDegree[own] ?? 0) * k / total
                for candidate in towards.keys.sorted() {
                    let gain = (towards[candidate] ?? 0) - (groupDegree[candidate] ?? 0) * k / total
                    if gain > bestGain + 1e-9 {
                        best = candidate
                        bestGain = gain
                    }
                }
                group[concept] = best
                groupDegree[best, default: 0] += k
                if best != own { moved = true }
            }
            if !moved { break }
        }

        var members: [String: [String]] = [:]
        for concept in ids { members[group[concept] ?? concept, default: []].append(concept) }
        let ranked = members.values.map { concepts -> [SpaceMember] in
            let inside = Set(concepts)
            return concepts.map { concept in
                let linked = sum(neighbours[concept] ?? [:], where: inside.contains)
                let count = Double(thoughtCounts[concept] ?? 0)
                return SpaceMember(conceptID: concept, weight: linked * log(1 + count))
            }
            .sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.conceptID < $1.conceptID }
        }
        func mentions(_ group: [SpaceMember]) -> Int {
            group.reduce(0) { $0 + (thoughtCounts[$1.conceptID] ?? 0) }
        }
        return ranked.sorted { x, y in
            let (mx, my) = (mentions(x), mentions(y))
            if mx != my { return mx > my }
            if x.count != y.count { return x.count > y.count }
            return (x.map(\.conceptID).min() ?? "") < (y.map(\.conceptID).min() ?? "")
        }
    }
}

/// A small seeded random number generator, so shuffles repeat exactly (SplitMix64).
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    /// A Fisher–Yates shuffle written out, so the order stays the same across Swift versions (the standard
    /// library's `shuffled(using:)` promises no particular order).
    mutating func shuffled<T>(_ items: [T]) -> [T] {
        var items = items
        guard items.count > 1 else { return items }
        for i in stride(from: items.count - 1, to: 0, by: -1) {
            let j = Int(next() % UInt64(i + 1))
            items.swapAt(i, j)
        }
        return items
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
