import Foundation

/// A word that got its place between rebuilds.
public struct SettledConcept: Sendable, Equatable {
    public var conceptID: String
    public var position: SIMD3<Double>
    /// The globe it joined; nil when it floats on its own.
    public var globeID: String?
    /// Its rank in that globe (see `SpaceMember.weight`); 0 when it floats.
    public var weight: Double

    public init(conceptID: String, position: SIMD3<Double>, globeID: String?, weight: Double) {
        self.conceptID = conceptID
        self.position = position
        self.globeID = globeID
        self.weight = weight
    }
}

/// Keeps space stable between rebuilds (ADR 0017): globes and placed words never move. A new concept joins
/// the globe of the concept it shares the most thoughts with and settles on its surface near the words it is
/// linked to; one without links into a globe floats on its own outside them, until it gets some.
public enum SpacePlacement {
    /// Stored with positions placed between rebuilds.
    public static let method = "settled@1"

    /// - Parameter thoughtCounts: every concept there is now, with how many thoughts mention it. Words that
    ///   are gone leave the map; a globe left without words goes with them.
    /// - Returns: the words that got a (new) place, in the order they were placed.
    public static func settle(
        _ map: inout SpaceMap, thoughtCounts: [String: Int], links: [SpaceLink], rule: SpaceLayoutRule
    ) -> [SettledConcept] {
        map.positions = map.positions.filter { thoughtCounts[$0.key] != nil }
        map.globes = map.globes.compactMap { globe in
            var globe = globe
            globe.members.removeAll { thoughtCounts[$0.conceptID] == nil }
            return globe.members.isEmpty ? nil : globe
        }
        var globeOf: [String: Int] = [:]
        for (index, globe) in map.globes.enumerated() {
            for member in globe.members { globeOf[member.conceptID] = index }
        }
        var linksOf: [String: [SpaceLink]] = [:]
        for link in links.sorted(by: { ($0.a, $0.b) < ($1.a, $1.b) })
        where thoughtCounts[link.a] != nil && thoughtCounts[link.b] != nil {
            linksOf[link.a, default: []].append(link)
            linksOf[link.b, default: []].append(link)
        }
        let waiting = thoughtCounts.keys
            .filter { map.positions[$0] == nil || globeOf[$0] == nil }
            .sorted { (thoughtCounts[$0] ?? 0, $1) > (thoughtCounts[$1] ?? 0, $0) }

        var settled: [SettledConcept] = []
        func place(_ concept: String, on index: Int) {
            let globe = map.globes[index]
            let inside = (linksOf[concept] ?? []).filter { globeOf[$0.other(than: concept)] == index }
            let position = join(globe, linkedBy: inside, seenFrom: concept, positions: map.positions, rule: rule)
            let weight = inside.reduce(0) { $0 + $1.strength } * log(1 + Double(thoughtCounts[concept] ?? 0))
            map.globes[index].members.append(SpaceMember(conceptID: concept, weight: weight))
            map.globes[index].members.sort {
                $0.weight != $1.weight ? $0.weight > $1.weight : $0.conceptID < $1.conceptID
            }
            map.positions[concept] = position
            globeOf[concept] = index
            settled.append(SettledConcept(conceptID: concept, position: position, globeID: globe.id, weight: weight))
        }

        // A word joins once the concept it shares the most thoughts with is on a globe. When every waiting word
        // waits for another newcomer, the strongest tie anyone has into a globe goes first, and the others
        // follow it round after round.
        var remaining = waiting
        while true {
            var joined = false
            for concept in remaining {
                guard let strongest = (linksOf[concept] ?? []).min(by: { closer($0, than: $1, seenFrom: concept) }),
                    let index = globeOf[strongest.other(than: concept)]
                else { continue }
                place(concept, on: index)
                joined = true
            }
            remaining.removeAll { globeOf[$0] != nil }
            if joined { continue }
            var first: (concept: String, link: SpaceLink)?
            for concept in remaining {
                for link in linksOf[concept] ?? [] where globeOf[link.other(than: concept)] != nil {
                    if let current = first, !tighter(link, concept, than: current.link, current.concept) { continue }
                    first = (concept, link)
                }
            }
            guard let first, let index = globeOf[first.link.other(than: first.concept)] else { break }
            place(first.concept, on: index)
            remaining.removeAll { $0 == first.concept }
        }
        let floating = remaining.filter { map.positions[$0] == nil }
        if !floating.isEmpty {
            var spots = FloatingSpots(map: map, globeOf: globeOf, rule: rule)
            for concept in floating {
                let position = spots.take()
                map.positions[concept] = position
                settled.append(SettledConcept(conceptID: concept, position: position, globeID: nil, weight: 0))
            }
        }
        return settled
    }

    /// Between two waiting words' ties into globes: more shared thoughts first, then the stronger link, then ids.
    private static func tighter(_ x: SpaceLink, _ xConcept: String, than y: SpaceLink, _ yConcept: String) -> Bool {
        if x.sharedThoughts != y.sharedThoughts { return x.sharedThoughts > y.sharedThoughts }
        if x.strength != y.strength { return x.strength > y.strength }
        return (xConcept, x.other(than: xConcept)) < (yConcept, y.other(than: yConcept))
    }

    /// The partner shared with most first; then the stronger link; then the partner's id.
    private static func closer(_ x: SpaceLink, than y: SpaceLink, seenFrom concept: String) -> Bool {
        if x.sharedThoughts != y.sharedThoughts { return x.sharedThoughts > y.sharedThoughts }
        if x.strength != y.strength { return x.strength > y.strength }
        return x.other(than: concept) < y.other(than: concept)
    }

    /// A spot on the globe's surface as near as it can be to the linked words while keeping clear of all.
    private static func join(
        _ globe: SpaceGlobe, linkedBy links: [SpaceLink], seenFrom concept: String,
        positions: [String: SIMD3<Double>], rule: SpaceLayoutRule
    ) -> SIMD3<Double> {
        func direction(_ id: String) -> SIMD3<Double>? {
            positions[id].map { Sphere.normalized($0 - globe.centre, fallback: SIMD3(0, 1, 0)) }
        }
        let taken = globe.members.compactMap { direction($0.conceptID) }
        let pull = links.reduce(SIMD3<Double>.zero) { sum, link in
            sum + (direction(link.other(than: concept)) ?? .zero) * Double(link.sharedThoughts)
        }
        let first = links.first.flatMap { direction($0.other(than: concept)) } ?? SIMD3(0, 1, 0)
        let target = Sphere.normalized(pull, fallback: first)
        let spacing = rule.spacing(words: globe.members.count + 1, share: rule.settleSpacing)
        let candidates = [target] + Sphere.fibonacci(max(rule.settleCandidates, 1))

        func clearance(_ point: SIMD3<Double>) -> Double {
            taken.map { Sphere.length($0 - point) }.min() ?? 2
        }
        let free = candidates.filter { clearance($0) >= spacing }
        let best =
            free.max { ($0 * target).sum() < ($1 * target).sum() }
            ?? candidates.max { clearance($0) < clearance($1) } ?? target
        return globe.centre + best * globe.radius
    }
}

/// Spots for words on their own: outside every globe, each as far as it can be from all other words. Words on
/// their own share one shell, so the shell doesn't grow as more come. Each spot's room to its nearest word is
/// worked out once and only narrowed as words are placed, so placing many stays cheap in a big space.
private struct FloatingSpots {
    private var spots: [SIMD3<Double>] = []
    /// Squared distance from each spot to its nearest word.
    private var room: [Double] = []
    private var words: [SIMD3<Double>]
    private var shell: Double
    private let gap: Double
    private let count: Int

    init(map: SpaceMap, globeOf: [String: Int], rule: SpaceLayoutRule) {
        let outside = (map.globes.map { Sphere.length($0.centre) + $0.radius }.max() ?? 0) + rule.loneGap
        let lone = map.positions.filter { globeOf[$0.key] == nil }.values.map(Sphere.length).max() ?? 0
        shell = max(outside, lone)
        gap = rule.loneGap
        count = max(rule.settleCandidates, 1)
        words = Array(map.positions.values)
        spread()
    }

    /// The roomiest spot. Once no spot keeps the gap to every word, the shell moves out by one gap: every word
    /// so far is then at least a gap away from all of its spots.
    mutating func take() -> SIMD3<Double> {
        var best = roomiest()
        if room[best] < gap * gap, gap > 0 {
            shell += gap
            spread()
            best = roomiest()
        }
        let spot = spots[best]
        words.append(spot)
        for index in spots.indices { room[index] = min(room[index], Self.squaredDistance(spots[index], spot)) }
        return spot
    }

    private func roomiest() -> Int {
        var best = 0
        for index in room.indices where room[index] > room[best] { best = index }
        return best
    }

    private mutating func spread() {
        spots = Sphere.fibonacci(count).map { $0 * shell }
        room = spots.map { spot in
            words.reduce(Double.infinity) { nearest, word in min(nearest, Self.squaredDistance(spot, word)) }
        }
    }

    private static func squaredDistance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        let d = a - b
        return (d * d).sum()
    }
}
