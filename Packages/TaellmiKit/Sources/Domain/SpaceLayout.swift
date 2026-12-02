import Foundation

/// How space is laid out. The numbers come from config (`space.*` settings); positions are in world units.
public struct SpaceLayoutRule: Sendable, Equatable {
    /// A globe's radius: `globeRadius + globeRadiusPerWord × √words`.
    public var globeRadius: Double
    public var globeRadiusPerWord: Double
    /// The smallest gap between two globes' surfaces.
    public var globeGap: Double
    /// How far words on their own float outside the globes, and apart from each other.
    public var loneGap: Double
    /// How strongly links between two constellations pull their globes together.
    public var globePull: Double
    /// How strongly every globe is drawn towards the middle, so space stays compact.
    public var globeGravity: Double
    public var centreIterations: Int
    public var surfaceIterations: Int
    /// Spacing of words on a globe, as a share of an even spread.
    public var wordSpacing: Double
    /// How strongly a link pulls its two words together on their globe.
    public var linkPull: Double
    /// Spots tried for a word that settles between rebuilds.
    public var settleCandidates: Int
    /// Spacing a word that settles between rebuilds keeps from the others, as a share of an even spread.
    public var settleSpacing: Double

    public init(
        globeRadius: Double, globeRadiusPerWord: Double, globeGap: Double, loneGap: Double, globePull: Double,
        globeGravity: Double, centreIterations: Int, surfaceIterations: Int, wordSpacing: Double, linkPull: Double,
        settleCandidates: Int, settleSpacing: Double
    ) {
        self.globeRadius = globeRadius
        self.globeRadiusPerWord = globeRadiusPerWord
        self.globeGap = globeGap
        self.loneGap = loneGap
        self.globePull = globePull
        self.globeGravity = globeGravity
        self.centreIterations = centreIterations
        self.surfaceIterations = surfaceIterations
        self.wordSpacing = wordSpacing
        self.linkPull = linkPull
        self.settleCandidates = settleCandidates
        self.settleSpacing = settleSpacing
    }

    /// The radius of a globe holding `words` words.
    public func radius(words: Int) -> Double {
        globeRadius + globeRadiusPerWord * Double(words).squareRoot()
    }

    /// The smallest angle-free distance (chord on the unit sphere) between words of a globe of `words` words.
    func spacing(words: Int, share: Double) -> Double {
        min(share * (4 * Double.pi / Double(max(words, 1))).squareRoot(), 2)
    }

    /// Stored with positions placed by a rebuild, so they say how they were made.
    public var method: String {
        "globes@1(radius=\(globeRadius)+\(globeRadiusPerWord)√n,gap=\(globeGap),lone_gap=\(loneGap),"
            + "pull=\(globePull),gravity=\(globeGravity),iterations=\(centreIterations)/\(surfaceIterations),"
            + "spacing=\(wordSpacing),link_pull=\(linkPull))"
    }
}

/// One constellation as a globe: its words sit on the surface.
public struct SpaceGlobe: Sendable, Equatable, Identifiable {
    public var id: String
    public var centre: SIMD3<Double>
    public var radius: Double
    /// Heaviest first.
    public var members: [SpaceMember]

    public init(id: String, centre: SIMD3<Double>, radius: Double, members: [SpaceMember]) {
        self.id = id
        self.centre = centre
        self.radius = radius
        self.members = members
    }
}

/// Where everything is in space: the globes, and every word's position (also the words on their own).
public struct SpaceMap: Sendable, Equatable {
    public var globes: [SpaceGlobe]
    public var positions: [String: SIMD3<Double>]

    public init(globes: [SpaceGlobe] = [], positions: [String: SIMD3<Double>] = [:]) {
        self.globes = globes
        self.positions = positions
    }
}

/// Lays out constellations as globes (ADR 0017): centres apart by size and pulled together by links between
/// groups; each word on its globe's surface, near the words it is linked to; a constellation of one is no
/// globe and floats outside them.
public enum SpaceLayout {
    /// - Parameter groups: constellations, as `Constellations.find` returns them.
    /// - Parameter progress: called with 0…1 as the work goes on.
    public static func layout(
        groups: [[SpaceMember]], links: [SpaceLink], rule: SpaceLayoutRule, progress: (Double) -> Void = { _ in }
    ) -> SpaceMap {
        progress(0)
        let links = links.sorted { ($0.a, $0.b) < ($1.a, $1.b) }
        let globeGroups = groups.filter { $0.count > 1 }
        let radii = globeGroups.map { rule.radius(words: $0.count) }
        let centres = placeCentres(globeGroups, radii: radii, links: links, rule: rule) { progress(0.5 * $0) }

        var map = SpaceMap()
        for (index, members) in globeGroups.enumerated() {
            let directions = surface(members, links: links, rule: rule)
            for (member, direction) in zip(members, directions) {
                map.positions[member.conceptID] = centres[index] + direction * radii[index]
            }
            map.globes.append(
                SpaceGlobe(
                    id: "constellation:\(index + 1)", centre: centres[index], radius: radii[index], members: members))
            progress(0.5 + 0.45 * Double(index + 1) / Double(globeGroups.count))
        }

        let lone = groups.filter { $0.count == 1 }.compactMap(\.first)
        if !lone.isEmpty {
            let points = Sphere.fibonacci(lone.count)
            let outside = (map.globes.map { Sphere.length($0.centre) + $0.radius }.max() ?? 0) + rule.loneGap
            let shell = max(outside, rule.loneGap / Sphere.closest(points))
            for (word, point) in zip(lone, points) { map.positions[word.conceptID] = point * shell }
        }
        progress(1)
        return map
    }

    /// Globe centres: apart by at least their radii plus the gap, linked constellations drawn together,
    /// everything drawn gently to the middle. Returned around the origin.
    static func placeCentres(
        _ groups: [[SpaceMember]], radii: [Double], links: [SpaceLink], rule: SpaceLayoutRule,
        progress: (Double) -> Void
    ) -> [SIMD3<Double>] {
        let count = groups.count
        guard count > 1 else { return Array(repeating: .zero, count: count) }
        var groupOf: [String: Int] = [:]
        for (index, members) in groups.enumerated() {
            for member in members { groupOf[member.conceptID] = index }
        }
        var between = Array(repeating: Array(repeating: 0.0, count: count), count: count)
        for link in links {
            guard let i = groupOf[link.a], let j = groupOf[link.b], i != j else { continue }
            between[i][j] += link.strength
            between[j][i] += link.strength
        }
        func want(_ i: Int, _ j: Int) -> Double { radii[i] + radii[j] + rule.globeGap }
        let widest = (0..<count).flatMap { i in ((i + 1)..<count).map { want(i, $0) } }.max() ?? 0
        var centres = Sphere.fibonacci(count).map { $0 * widest * Double(count).squareRoot() }

        let iterations = max(rule.centreIterations, 1)
        for step in 0..<iterations {
            let cool = 1 - Double(step) / Double(iterations)
            for i in 0..<count {
                for j in (i + 1)..<count {
                    let d = centres[j] - centres[i]
                    let distance = max(Sphere.length(d), 1e-6)
                    let wanted = want(i, j)
                    var shift = distance < wanted ? (distance - wanted) / 2 : 0
                    let linked = between[i][j]
                    if linked > 0 {
                        shift += rule.globePull * linked / (1 + linked) * (distance - wanted) * cool
                    }
                    let move = d / distance * shift
                    centres[i] += move
                    centres[j] -= move
                }
            }
            for i in 0..<count { centres[i] *= 1 - rule.globeGravity * cool }
            if step % max(iterations / 10, 1) == 0 { progress(Double(step) / Double(iterations)) }
        }
        let middle = centres.reduce(SIMD3<Double>.zero, +) / Double(count)
        progress(1)
        return centres.map { $0 - middle }
    }

    /// Unit directions for a globe's words: spread evenly, then linked words drawn together while every
    /// pair keeps the spacing. Starts from a walk along the strongest links, so neighbours start close.
    static func surface(_ members: [SpaceMember], links: [SpaceLink], rule: SpaceLayoutRule) -> [SIMD3<Double>] {
        let count = members.count
        var index: [String: Int] = [:]
        for (i, member) in members.enumerated() { index[member.conceptID] = i }
        let inside = links.compactMap { link -> (Int, Int, Double)? in
            guard let i = index[link.a], let j = index[link.b] else { return nil }
            return (i, j, link.strength)
        }
        var directions = Array(repeating: SIMD3<Double>.zero, count: count)
        let spread = Sphere.fibonacci(count)
        for (slot, member) in walk(count: count, links: inside).enumerated() { directions[member] = spread[slot] }
        let start = directions

        let spacing = rule.spacing(words: count, share: rule.wordSpacing)
        let iterations = max(rule.surfaceIterations, 1)
        for step in 0..<iterations {
            let cool = 1 - Double(step) / Double(iterations)
            for (i, j, strength) in inside {
                let d = directions[j] - directions[i]
                let distance = Sphere.length(d)
                guard distance > spacing else { continue }
                let move = d * (rule.linkPull * strength * cool * (distance - spacing) / distance / 2)
                directions[i] += move
                directions[j] -= move
            }
            for i in 0..<count {
                for j in (i + 1)..<count {
                    let d = directions[j] - directions[i]
                    let distance = Sphere.length(d)
                    guard distance < spacing, distance > 1e-9 else { continue }
                    let move = d * ((spacing - distance) / distance / 2)
                    directions[i] -= move
                    directions[j] += move
                }
            }
            for i in 0..<count { directions[i] = Sphere.normalized(directions[i], fallback: start[i]) }
        }
        return directions
    }

    /// Member indices in the order of a walk from the heaviest word along the strongest links.
    private static func walk(count: Int, links: [(Int, Int, Double)]) -> [Int] {
        var neighbours = Array(repeating: [(Int, Double)](), count: count)
        for (i, j, strength) in links {
            neighbours[i].append((j, strength))
            neighbours[j].append((i, strength))
        }
        var order: [Int] = []
        var seen = Set<Int>()
        for root in 0..<count where !seen.contains(root) {
            var queue = [root]
            seen.insert(root)
            while !queue.isEmpty {
                let next = queue.removeFirst()
                order.append(next)
                for (other, _) in neighbours[next].sorted(by: { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 })
                where !seen.contains(other) {
                    seen.insert(other)
                    queue.append(other)
                }
            }
        }
        return order
    }
}

/// Points and distances on spheres.
enum Sphere {
    /// `count` points spread evenly over the unit sphere, from top to bottom along a spiral.
    static func fibonacci(_ count: Int) -> [SIMD3<Double>] {
        let angle = Double.pi * (3 - Double(5).squareRoot())
        return (0..<count).map { i in
            let y = 1 - (Double(i) + 0.5) / Double(count) * 2
            let r = (1 - y * y).squareRoot()
            let theta = angle * Double(i)
            return SIMD3(cos(theta) * r, y, sin(theta) * r)
        }
    }

    /// The smallest distance between any two of `points` (2 for fewer than two: the sphere's diameter).
    static func closest(_ points: [SIMD3<Double>]) -> Double {
        var smallest = 2.0
        for (i, a) in points.enumerated() {
            for b in points[(i + 1)...] { smallest = min(smallest, length(a - b)) }
        }
        return max(smallest, 1e-6)
    }

    static func length(_ v: SIMD3<Double>) -> Double { (v * v).sum().squareRoot() }

    static func normalized(_ v: SIMD3<Double>, fallback: SIMD3<Double>) -> SIMD3<Double> {
        let l = length(v)
        return l > 1e-12 ? v / l : fallback
    }
}
