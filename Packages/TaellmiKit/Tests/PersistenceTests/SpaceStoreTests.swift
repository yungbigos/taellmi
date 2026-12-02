import Domain
import Foundation
import GRDB
import Persistence
import TestSupport
import Testing

@Suite("Space saved in the graph: links, constellations, positions")
struct SpaceStoreTests {
    typealias Harness = UnderstandingStoreTests.Harness

    private func mention(_ kind: String, _ name: String, _ range: Range<Int>) -> ConceptMention {
        ConceptMention(kind: kind, name: name, utf16Range: range)
    }

    private let kim = UnderstandingStore.conceptID(kind: "person", name: "Kim")
    private let isar = UnderstandingStore.conceptID(kind: "place", name: "Isar")
    private let lea = UnderstandingStore.conceptID(kind: "person", name: "Lea")

    /// Two thoughts: Kim and the Isar; then Kim and Lea.
    private func twoThoughts() throws -> (Harness, SpaceStore, AppDatabase) {
        let database = try makeSeededDatabase()
        let h = try Harness(database: database)
        try h.add("a", ["Mit Kim an der Isar."])
        try h.add("b", ["Kim und Lea grüßen."])
        try h.understand("a", summary: nil, [mention("person", "Kim", 4..<7), mention("place", "Isar", 15..<19)])
        try h.understand("b", summary: nil, [mention("person", "Kim", 0..<3), mention("person", "Lea", 8..<11)])
        return (h, SpaceStore(database: database), database)
    }

    private func builtMap() -> SpaceMap {
        SpaceMap(
            globes: [
                SpaceGlobe(
                    id: "constellation:1", centre: SIMD3(1.5, -2, 0.25), radius: 8.9,
                    members: [SpaceMember(conceptID: kim, weight: 0.9), SpaceMember(conceptID: isar, weight: 0.4)])
            ],
            positions: [kim: SIMD3(1.5, 6.9, 0.25), isar: SIMD3(1.5, -10.9, 0.25), lea: SIMD3(30, 0, 0)])
    }

    @Test("reads which concepts each thought mentions")
    func conceptsByThought() throws {
        let (_, store, _) = try twoThoughts()
        #expect(Set(try store.conceptsByThought()) == [[kim, isar], [kim, lea]])
    }

    @Test("links are saved as co_occurs edges, with the shared thoughts as evidence and how they were made")
    func savesLinks() throws {
        let (_, store, database) = try twoThoughts()
        let links = [
            SpaceLink(kim, isar, sharedThoughts: 1, strength: 0.7),
            SpaceLink(kim, lea, sharedThoughts: 1, strength: 0.7),
        ]

        try store.replaceLinks(links, method: "co_occurs@1(test)", now: sampleDate)

        #expect(Set(try store.links()) == Set(links))
        let row = try #require(
            try database.reader.read { db in
                try Row.fetchOne(db, sql: "SELECT * FROM edge WHERE kind = 'co_occurs' AND to_id = ?", arguments: [lea])
            })
        #expect(row["method"] as String == "co_occurs@1(test)")
        #expect(row["evidence_json"] as String == #"{"shared":1}"#)
    }

    @Test("saving links again replaces them: gone ones go, changed ones change")
    func replacesLinks() throws {
        let (_, store, _) = try twoThoughts()
        try store.replaceLinks(
            [
                SpaceLink(kim, isar, sharedThoughts: 1, strength: 0.7),
                SpaceLink(kim, lea, sharedThoughts: 1, strength: 0.7),
            ],
            method: "m", now: sampleDate)

        try store.replaceLinks([SpaceLink(kim, lea, sharedThoughts: 2, strength: 0.9)], method: "m", now: sampleDate)

        #expect(try store.links() == [SpaceLink(kim, lea, sharedThoughts: 2, strength: 0.9)])
    }

    @Test("a rebuilt space is saved as constellations with members and positions, and read back the same")
    func savesMap() throws {
        let (_, store, database) = try twoThoughts()

        try store.replaceMap(builtMap(), constellations: "louvain@1(test)", layout: "globes@1(test)", now: sampleDate)

        #expect(try store.map() == builtMap())
        let kinds = try database.reader.read { db in
            try String.fetchAll(db, sql: "SELECT kind FROM node WHERE id = 'constellation:1'")
        }
        #expect(kinds == ["cluster"])
        let membership = try database.reader.read { db in
            try Row.fetchAll(db, sql: "SELECT from_id, method FROM edge WHERE kind = 'member_of' ORDER BY weight DESC")
        }
        #expect(membership.map { $0["from_id"] as String } == [kim, isar])
        #expect(membership.allSatisfy { $0["method"] as String == "louvain@1(test)" })
    }

    @Test("positions say how they were made: by the layout, or settled in during the rebuild")
    func positionMethods() throws {
        let (_, store, database) = try twoThoughts()

        try store.replaceMap(
            builtMap(), constellations: "louvain@1(test)", layout: "globes@1(test)", settled: [lea], now: sampleDate)

        let methods = try database.reader.read { db in
            try Dictionary(
                uniqueKeysWithValues: Row.fetchAll(db, sql: "SELECT concept_id, method FROM space_position").map {
                    ($0["concept_id"] as String, $0["method"] as String)
                })
        }
        #expect(methods == [kim: "globes@1(test)", isar: "globes@1(test)", lea: SpacePlacement.method])
    }

    @Test("a concept removed in the meantime is skipped, not an error")
    func vanishedConcept() throws {
        let (_, store, _) = try twoThoughts()
        let gone = UnderstandingStore.conceptID(kind: "person", name: "Niemand")
        var map = builtMap()
        map.positions[gone] = SIMD3(9, 9, 9)
        map.globes[0].members.append(SpaceMember(conceptID: gone, weight: 0.1))

        try store.replaceMap(map, constellations: "m", layout: "g", now: sampleDate)
        try store.replaceLinks([SpaceLink(kim, gone, sharedThoughts: 1, strength: 0.5)], method: "m", now: sampleDate)

        #expect(try store.map() == builtMap())
        #expect(try store.links().isEmpty)
    }

    @Test("a rebuild replaces the whole space")
    func rebuildReplaces() throws {
        let (_, store, _) = try twoThoughts()
        try store.replaceMap(builtMap(), constellations: "m", layout: "g", now: sampleDate)
        let other = SpaceMap(positions: [kim: SIMD3(0, 8, 0), isar: SIMD3(0, -8, 0), lea: SIMD3(8, 0, 0)])

        try store.replaceMap(other, constellations: "m", layout: "g", now: sampleDate)

        #expect(try store.map() == other)
    }

    @Test("a concept that is gone takes its place and its membership with it")
    func goneConcept() throws {
        let (h, store, _) = try twoThoughts()
        try store.replaceMap(builtMap(), constellations: "m", layout: "g", now: sampleDate)

        try h.understand("a", summary: nil, [mention("person", "Kim", 4..<7)])

        let map = try store.map()
        #expect(map.positions[isar] == nil)
        #expect(map.globes.first?.members.map(\.conceptID) == [kim])
    }

    @Test("words settled between rebuilds are saved; a constellation left without words goes")
    func savesSettled() throws {
        let (h, store, _) = try twoThoughts()
        try store.replaceMap(
            SpaceMap(
                globes: [
                    SpaceGlobe(
                        id: "constellation:1", centre: .zero, radius: 8,
                        members: [SpaceMember(conceptID: isar, weight: 1)]),
                    SpaceGlobe(
                        id: "constellation:2", centre: SIMD3(40, 0, 0), radius: 8,
                        members: [SpaceMember(conceptID: lea, weight: 1)]),
                ],
                positions: [isar: SIMD3(0, 8, 0), lea: SIMD3(48, 0, 0)]),
            constellations: "m", layout: "g", now: sampleDate)
        try h.understand("b", summary: nil, [mention("person", "Kim", 0..<3)])

        try store.save(
            settled: [
                SettledConcept(conceptID: kim, position: SIMD3(0, -8, 0), globeID: "constellation:1", weight: 0.5)
            ],
            now: sampleDate)

        let map = try store.map()
        #expect(map.globes.map(\.id) == ["constellation:1"])
        #expect(map.globes.first?.members.map(\.conceptID) == [isar, kim])
        #expect(map.positions[kim] == SIMD3(0, -8, 0))
    }

    @Test("renaming a concept or changing its kind keeps its place in space and its constellation")
    func renameKeepsPlace() throws {
        let (h, store, _) = try twoThoughts()
        try store.replaceMap(builtMap(), constellations: "m", layout: "g", now: sampleDate)
        var curation = ConceptCuration()
        curation.rename(ConceptName(kind: "person", name: "Kim"), to: "Kimberly")
        curation.changeKind(ConceptName(kind: "place", name: "Isar"), to: "topic")

        try h.store.apply(curation)

        let map = try store.map()
        let kimberly = UnderstandingStore.conceptID(kind: "person", name: "Kimberly")
        let isarTopic = UnderstandingStore.conceptID(kind: "topic", name: "Isar")
        #expect(map.positions[kimberly] == builtMap().positions[kim])
        #expect(map.positions[isarTopic] == builtMap().positions[isar])
        #expect(Set(map.globes.first?.members.map(\.conceptID) ?? []) == [kimberly, isarTopic])
        #expect(map.positions[kim] == nil)
    }

    @Test("merging into a concept that has a place keeps that place; the merged one's place goes")
    func mergeKeepsTarget() throws {
        let (h, store, _) = try twoThoughts()
        try store.replaceMap(builtMap(), constellations: "m", layout: "g", now: sampleDate)
        var curation = ConceptCuration()
        curation.merge(
            [ConceptName(kind: "person", name: "Lea"), ConceptName(kind: "person", name: "Kim")],
            into: ConceptName(kind: "person", name: "Kim"))

        try h.store.apply(curation)

        let map = try store.map()
        #expect(map.positions[kim] == builtMap().positions[kim])
        #expect(map.positions[lea] == nil)
    }

    @Test("undoing a merge hands the merged concept's place to neither half: both settle anew")
    func splitSettlesAnew() throws {
        let database = try makeSeededDatabase()
        let h = try Harness(database: database)
        let store = SpaceStore(database: database)
        try h.add("a", ["Mit Kym."])
        try h.add("b", ["Kimm kommt."])
        try h.understand("a", summary: nil, [mention("person", "Kym", 4..<7)])
        try h.understand("b", summary: nil, [mention("person", "Kimm", 0..<4)])
        var merged = ConceptCuration()
        merged.merge(
            [ConceptName(kind: "person", name: "Kym"), ConceptName(kind: "person", name: "Kimm")],
            into: ConceptName(kind: "person", name: "Sam"))
        try h.store.apply(merged)
        let sam = UnderstandingStore.conceptID(kind: "person", name: "Sam")
        try store.replaceMap(
            SpaceMap(positions: [sam: SIMD3(8, 0, 0)]), constellations: "m", layout: "g", now: sampleDate)

        try h.store.apply(ConceptCuration())

        #expect(try store.map().positions.isEmpty)
    }

    @Test("the fingerprint of the mentions changes when what a thought mentions changes")
    func fingerprint() throws {
        let (h, store, _) = try twoThoughts()
        let before = try store.mentionsFingerprint()
        #expect(try store.mentionsFingerprint() == before)

        try h.understand("b", summary: nil, [mention("person", "Kim", 0..<3)])

        #expect(try store.mentionsFingerprint() != before)
    }
}
