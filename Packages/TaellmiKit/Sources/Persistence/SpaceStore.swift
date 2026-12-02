import Domain
import Foundation
import GRDB

/// Space in the graph (ADR 0017), all derived from the mentions and rebuilt from them:
/// - links as `co_occurs` edges between concepts, the shared thoughts as evidence;
/// - constellations as `cluster` nodes (`constellation:<n>`) holding their globe's centre and radius, with a
///   `member_of` edge from each concept, weighted by its rank;
/// - every concept's position in `space_position`, which goes with the concept.
/// Rows are only written for concepts that still exist, so a concept removed meanwhile is skipped, not an error.
public struct SpaceStore: Sendable {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    /// The concepts each thought mentions, one set per thought that mentions any.
    public func conceptsByThought() throws -> [Set<String>] {
        try database.reader.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT DISTINCT f.entry_id, e.to_id FROM edge e JOIN node f ON f.id = e.from_id
                    WHERE e.kind = ? AND f.entry_id IS NOT NULL
                    """, arguments: [GraphKinds.mentions])
            var byThought: [String: Set<String>] = [:]
            for row in rows { byThought[row["entry_id"], default: []].insert(row["to_id"]) }
            return byThought.keys.sorted().compactMap { byThought[$0] }
        }
    }

    /// Changes whenever any thought's concepts change: mentions edges are never updated in place, only removed
    /// and added under new, never reused ids. One indexed query, so checking often stays cheap.
    public func mentionsFingerprint() throws -> String {
        try database.reader.read { db in
            let row = try Row.fetchOne(
                db, sql: "SELECT COUNT(*) AS count, COALESCE(MAX(id), 0) AS newest FROM edge WHERE kind = ?",
                arguments: [GraphKinds.mentions])
            let count: Int = row?["count"] ?? 0
            let newest: Int = row?["newest"] ?? 0
            return "\(count)/\(newest)"
        }
    }

    public func links() throws -> [SpaceLink] {
        try database.reader.read { db in try Self.links(db).map(\.link) }
    }

    /// Saves the links, changing only rows that differ.
    public func replaceLinks(_ links: [SpaceLink], method: String, now: Date) throws {
        try database.writer.write { db in
            let existing = Dictionary(
                try Self.links(db).map { ("\($0.link.a)\u{1}\($0.link.b)", $0) },
                uniquingKeysWith: { first, _ in first })
            let wanted = Dictionary(links.map { ("\($0.a)\u{1}\($0.b)", $0) }, uniquingKeysWith: { first, _ in first })
            for (key, old) in existing where wanted[key] == nil {
                try db.execute(
                    sql: "DELETE FROM edge WHERE kind = ? AND from_id = ? AND to_id = ?",
                    arguments: [GraphKinds.coOccurs, old.link.a, old.link.b])
            }
            for (key, link) in wanted where existing[key]?.link != link || existing[key]?.method != method {
                try db.execute(
                    sql: """
                        INSERT INTO edge (kind, from_id, to_id, weight, evidence_json, method, created_at)
                        SELECT ?, ?, ?, ?, ?, ?, ?
                        WHERE EXISTS (SELECT 1 FROM node WHERE id = ?) AND EXISTS (SELECT 1 FROM node WHERE id = ?)
                        ON CONFLICT(kind, from_id, to_id) DO UPDATE SET weight = excluded.weight,
                            evidence_json = excluded.evidence_json, method = excluded.method,
                            created_at = excluded.created_at
                        """,
                    arguments: [
                        GraphKinds.coOccurs, link.a, link.b, link.strength, "{\"shared\":\(link.sharedThoughts)}",
                        method, now, link.a, link.b,
                    ])
            }
        }
    }

    /// The globes and every word's position, as last saved.
    public func map() throws -> SpaceMap {
        try database.reader.read { db in
            var members: [String: [SpaceMember]] = [:]
            for row in try Row.fetchAll(
                db,
                sql: """
                    SELECT from_id, to_id, weight FROM edge WHERE kind = ? AND to_id LIKE ?
                    ORDER BY weight DESC, from_id
                    """, arguments: [GraphKinds.memberOf, Self.constellationPrefix + "%"])
            {
                members[row["to_id"], default: []].append(SpaceMember(conceptID: row["from_id"], weight: row["weight"]))
            }
            let globes = try Row.fetchAll(
                db, sql: "SELECT id, payload_json FROM node WHERE kind = ? AND id LIKE ? ORDER BY ordinal, id",
                arguments: [GraphKinds.cluster, Self.constellationPrefix + "%"]
            ).map { row -> SpaceGlobe in
                let id: String = row["id"]
                let shape = (row["payload_json"] as String?).flatMap {
                    try? JSONDecoder().decode(GlobeShape.self, from: Data($0.utf8))
                }
                return SpaceGlobe(
                    id: id, centre: shape?.point ?? .zero, radius: shape?.radius ?? 0, members: members[id] ?? [])
            }
            var positions: [String: SIMD3<Double>] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT concept_id, x, y, z FROM space_position") {
                positions[row["concept_id"]] = SIMD3(row["x"], row["y"], row["z"])
            }
            return SpaceMap(globes: globes, positions: positions)
        }
    }

    /// A rebuild: every constellation and position is replaced.
    /// - Parameters:
    ///   - constellations: how the constellations were found (`ConstellationRule.method`).
    ///   - layout: how the globes were laid out (`SpaceLayoutRule.method`).
    ///   - settled: words that settled in during the rebuild, rather than being laid out.
    public func replaceMap(
        _ map: SpaceMap, constellations: String, layout: String, settled: Set<String> = [], now: Date
    ) throws {
        try database.writer.write { db in
            try db.execute(sql: "DELETE FROM space_position")
            try db.execute(
                sql: "DELETE FROM node WHERE kind = ? AND id LIKE ?",
                arguments: [GraphKinds.cluster, Self.constellationPrefix + "%"])
            for (ordinal, globe) in map.globes.enumerated() {
                let shape = String(
                    decoding: try JSONEncoder().encode(GlobeShape(centre: globe.centre, radius: globe.radius)),
                    as: UTF8.self)
                try db.execute(
                    sql: """
                        INSERT INTO node (id, kind, ordinal, payload_json, method, created_at)
                        VALUES (?, ?, ?, ?, ?, ?)
                        """, arguments: [globe.id, GraphKinds.cluster, ordinal, shape, constellations, now])
                for member in globe.members {
                    let method = settled.contains(member.conceptID) ? SpacePlacement.method : constellations
                    try Self.insertMembership(
                        member.conceptID, of: globe.id, weight: member.weight, method: method, now: now, db)
                }
            }
            for (concept, position) in map.positions {
                let method = settled.contains(concept) ? SpacePlacement.method : layout
                try Self.savePosition(position, of: concept, method: method, now: now, db)
            }
        }
    }

    /// Between rebuilds: saves the words that got a place, and removes constellations left without words.
    public func save(settled: [SettledConcept], now: Date) throws {
        try database.writer.write { db in
            for word in settled {
                try Self.savePosition(word.position, of: word.conceptID, method: SpacePlacement.method, now: now, db)
                if let globe = word.globeID {
                    try Self.insertMembership(
                        word.conceptID, of: globe, weight: word.weight, method: SpacePlacement.method, now: now, db)
                }
            }
            try db.execute(
                sql: """
                    DELETE FROM node WHERE kind = ? AND id LIKE ?
                    AND id NOT IN (SELECT to_id FROM edge WHERE kind = ?)
                    """, arguments: [GraphKinds.cluster, Self.constellationPrefix + "%", GraphKinds.memberOf])
        }
    }

    // MARK: - Rows

    /// Hands a concept's place in space and its constellation to the concept it became (a rename or a kind
    /// change), before the old one is removed. Called from the transaction that applies your curation.
    static func carryPlace(from old: String, to new: String, _ db: Database) throws {
        try db.execute(
            sql: """
                UPDATE space_position SET concept_id = ?
                WHERE concept_id = ? AND NOT EXISTS (SELECT 1 FROM space_position WHERE concept_id = ?)
                """, arguments: [new, old, new])
        try db.execute(
            sql: """
                UPDATE edge SET from_id = ? WHERE kind = ? AND from_id = ?
                AND NOT EXISTS (SELECT 1 FROM edge WHERE kind = ? AND from_id = ?)
                """, arguments: [new, GraphKinds.memberOf, old, GraphKinds.memberOf, new])
    }

    static let constellationPrefix = "constellation:"

    private static func links(_ db: Database) throws -> [(link: SpaceLink, method: String)] {
        try Row.fetchAll(
            db,
            sql: """
                SELECT from_id, to_id, weight, json_extract(evidence_json, '$.shared') AS shared, method
                FROM edge WHERE kind = ? ORDER BY from_id, to_id
                """, arguments: [GraphKinds.coOccurs]
        ).map { row in
            (
                SpaceLink(row["from_id"], row["to_id"], sharedThoughts: row["shared"] ?? 0, strength: row["weight"]),
                row["method"]
            )
        }
    }

    private static func savePosition(
        _ position: SIMD3<Double>, of concept: String, method: String, now: Date, _ db: Database
    ) throws {
        try db.execute(
            sql: """
                INSERT INTO space_position (concept_id, x, y, z, method, created_at)
                SELECT ?, ?, ?, ?, ?, ? WHERE EXISTS (SELECT 1 FROM node WHERE id = ?)
                ON CONFLICT(concept_id) DO UPDATE SET x = excluded.x, y = excluded.y, z = excluded.z,
                    method = excluded.method, created_at = excluded.created_at
                """, arguments: [concept, position.x, position.y, position.z, method, now, concept])
    }

    private static func insertMembership(
        _ concept: String, of globe: String, weight: Double, method: String, now: Date, _ db: Database
    ) throws {
        try db.execute(
            sql: """
                INSERT INTO edge (kind, from_id, to_id, weight, method, created_at)
                SELECT ?, ?, ?, ?, ?, ?
                WHERE EXISTS (SELECT 1 FROM node WHERE id = ?) AND EXISTS (SELECT 1 FROM node WHERE id = ?)
                ON CONFLICT(kind, from_id, to_id) DO UPDATE SET weight = excluded.weight, method = excluded.method
                """, arguments: [GraphKinds.memberOf, concept, globe, weight, method, now, concept, globe])
    }
}

/// A globe's place, kept in its cluster node.
private struct GlobeShape: Codable {
    var centre: [Double]
    var radius: Double

    init(centre: SIMD3<Double>, radius: Double) {
        self.centre = [centre.x, centre.y, centre.z]
        self.radius = radius
    }

    var point: SIMD3<Double>? {
        centre.count == 3 ? SIMD3(centre[0], centre[1], centre[2]) : nil
    }
}
