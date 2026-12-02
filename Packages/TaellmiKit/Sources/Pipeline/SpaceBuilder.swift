import Config
import Domain
import Foundation
import Persistence
import os

/// Keeps space up to date (ADR 0017). After understanding, links are recomputed and new words settle without
/// moving anything; constellations and positions are worked out afresh only by `rebuild`, the first time, and
/// while space has no constellation yet. The heavy part of a build runs off the actor, so an update meanwhile
/// returns at once instead of holding up the pipeline. Callers run it at `.utility`.
public actor SpaceBuilder {
    private let store: SpaceStore
    private let settings: SettingsStore
    private let now: @Sendable () -> Date
    private let logger = Logger(subsystem: "app.taellmi", category: "space")
    /// What the last update saw; with nothing new said and no setting changed, there is nothing to do.
    private var lastSeen: Seen?
    /// Builds under way; an update waits for none of them.
    private var builds = 0
    /// Counts builds started; only the newest one saves, so an older one finishing later can't win.
    private var lastBuild = 0
    /// Rules under which a build with links still gave no constellation (say, no passes allowed): no use
    /// building again for every new thought, which would only move the floating words around.
    private var globelessRules: SpaceRules?

    public init(store: SpaceStore, settings: SettingsStore, now: @escaping @Sendable () -> Date = Date.init) {
        self.store = store
        self.settings = settings
        self.now = now
    }

    /// New links, and new words settled in. Space is built when it never was, or has no constellation yet.
    public func update() async throws {
        guard builds == 0 else { return }
        let rules = try SpaceRules(settings: settings)
        let seen = Seen(fingerprint: try store.mentionsFingerprint(), rules: rules)
        guard seen != lastSeen else { return }
        let (counts, links) = try saveLinks(rules)
        var map = try store.map()
        if map.positions.isEmpty || (map.globes.isEmpty && !links.isEmpty && globelessRules != rules) {
            if !counts.isEmpty,
                let built = try await build(counts: counts, links: links, rules: rules, progress: { _ in }),
                built.globes.isEmpty, !links.isEmpty
            {
                globelessRules = rules
            }
        } else {
            let settled = SpacePlacement.settle(&map, thoughtCounts: counts, links: links, rule: rules.layout)
            try store.save(settled: settled, now: now())
            logger.info(
                "Space updated: \(links.count) links, \(map.globes.count) constellations, \(map.positions.count) words, \(settled.count) newly placed"
            )
        }
        lastSeen = seen
    }

    /// Works out links, constellations and every position afresh: the words move to new places.
    /// - Parameter progress: 0…1 as the work goes on.
    public func rebuild(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        progress(0)
        let rules = try SpaceRules(settings: settings)
        let fingerprint = try store.mentionsFingerprint()
        let (counts, links) = try saveLinks(rules)
        progress(0.1)
        _ = try await build(counts: counts, links: links, rules: rules) { progress(0.1 + 0.9 * $0) }
        lastSeen = Seen(fingerprint: fingerprint, rules: rules)
        progress(1)
    }

    private func saveLinks(_ rules: SpaceRules) throws -> (counts: [String: Int], links: [SpaceLink]) {
        let thoughts = try store.conceptsByThought()
        let rule = rules.links(thoughtsWithConcepts: thoughts.count)
        let links = SpaceLinks.links(thoughts: thoughts, rule: rule)
        try store.replaceLinks(links, method: rule.method, now: now())
        return (SpaceLinks.thoughtCounts(thoughts), links)
    }

    /// - Returns: the map it saved, or nil when a newer build started meanwhile and saves instead.
    @discardableResult
    private func build(
        counts: [String: Int], links: [SpaceLink], rules: SpaceRules, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> SpaceMap? {
        builds += 1
        defer { builds -= 1 }
        lastBuild += 1
        let mine = lastBuild
        let (map, settled) = await Task.detached(priority: .utility) {
            Self.compute(counts: counts, links: links, rules: rules, progress: progress)
        }.value
        guard mine == lastBuild else { return nil }
        try store.replaceMap(
            map, constellations: rules.constellations.method, layout: rules.layout.method, settled: settled,
            now: now())
        progress(1)
        logger.info("Space built: \(map.globes.count) constellations, \(map.positions.count) words")
        return map
    }

    private static func compute(
        counts: [String: Int], links: [SpaceLink], rules: SpaceRules, progress: (Double) -> Void
    ) -> (SpaceMap, Set<String>) {
        let groups = Constellations.find(thoughtCounts: counts, links: links, rule: rules.constellations)
        progress(0.2)
        var map = SpaceLayout.layout(groups: groups, links: links, rule: rules.layout) { progress(0.2 + 0.7 * $0) }
        // A linked word the constellations left on its own joins its strongest partner's globe right away,
        // so the next update finds nothing to move.
        let settled = SpacePlacement.settle(&map, thoughtCounts: counts, links: links, rule: rules.layout)
        return (map, Set(settled.map(\.conceptID)))
    }

    private struct Seen: Equatable {
        var fingerprint: String
        var rules: SpaceRules
    }
}

/// The `space.*` settings, read fresh for every update.
struct SpaceRules: Equatable {
    var linksPerConcept: Int
    var minStrength: Double
    var smallArchiveThoughts: Int
    var minSharedThoughtsSmall: Int
    var minSharedThoughts: Int
    var constellations: ConstellationRule
    var layout: SpaceLayoutRule

    init(settings: SettingsStore) throws {
        typealias Key = SettingKeys.Space
        func number(_ key: String) throws -> Double { try settings.number(key) }
        /// A count must be a whole number from 0; anything else is an invalid row, reported, never a crash.
        func count(_ key: String) throws -> Int {
            let value = try settings.number(key)
            guard value.isFinite, value >= 0, value <= Double(Int32.max), value.rounded() == value else {
                throw SettingsError.wrongType(key: key, expected: "whole number from 0")
            }
            return Int(value)
        }
        linksPerConcept = try count(Key.linksPerConcept)
        minStrength = try number(Key.linkMinStrength)
        smallArchiveThoughts = try count(Key.smallArchiveThoughts)
        minSharedThoughtsSmall = try count(Key.minSharedThoughtsSmall)
        minSharedThoughts = try count(Key.minSharedThoughts)
        constellations = ConstellationRule(
            seed: UInt64(try count(Key.seed)), maxPasses: try count(Key.constellationPasses))
        layout = SpaceLayoutRule(
            globeRadius: try number(Key.globeRadius), globeRadiusPerWord: try number(Key.globeRadiusPerWord),
            globeGap: try number(Key.globeGap), loneGap: try number(Key.loneGap),
            globePull: try number(Key.globePull), globeGravity: try number(Key.globeGravity),
            centreIterations: try count(Key.centreIterations), surfaceIterations: try count(Key.surfaceIterations),
            wordSpacing: try number(Key.wordSpacing), linkPull: try number(Key.linkPull),
            settleCandidates: try count(Key.settleCandidates), settleSpacing: try number(Key.settleSpacing))
    }

    func links(thoughtsWithConcepts: Int) -> SpaceLinkRule {
        SpaceLinkRule(
            linksPerConcept: linksPerConcept, minStrength: minStrength, thoughtsWithConcepts: thoughtsWithConcepts,
            smallArchiveThoughts: smallArchiveThoughts, minSharedThoughtsSmall: minSharedThoughtsSmall,
            minSharedThoughts: minSharedThoughts)
    }
}
