import Domain

/// The seeded layout numbers (Seeds/settings.json), repeated here because Domain tests read no config.
let exampleLayoutRule = SpaceLayoutRule(
    globeRadius: 5.5, globeRadiusPerWord: 2.4, globeGap: 20, loneGap: 8, globePull: 0.2, globeGravity: 0.003,
    centreIterations: 500, surfaceIterations: 160, wordSpacing: 0.95, linkPull: 0.5, settleCandidates: 256,
    settleSpacing: 0.5)

func member(_ id: String, _ weight: Double = 1) -> SpaceMember {
    SpaceMember(conceptID: id, weight: weight)
}

func spaceLink(_ a: String, _ b: String, _ strength: Double = 0.8, shared: Int = 2) -> SpaceLink {
    SpaceLink(a, b, sharedThoughts: shared, strength: strength)
}

/// Every pair of `names` linked.
func cliqueLinks(_ names: [String], _ strength: Double = 0.8) -> [SpaceLink] {
    names.indices.flatMap { i in names[(i + 1)...].map { spaceLink(names[i], $0, strength) } }
}

func distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
    let d = a - b
    return (d * d).sum().squareRoot()
}

func length(_ a: SIMD3<Double>) -> Double {
    (a * a).sum().squareRoot()
}
