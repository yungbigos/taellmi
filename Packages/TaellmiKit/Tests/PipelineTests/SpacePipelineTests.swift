import Config
import Dispatch
import Domain
import Foundation
import Persistence
import Pipeline
import Synchronization
import TestSupport
import Testing

@Suite("Space built in the background after understanding")
struct SpacePipelineTests {
    typealias Harness = PipelineRunnerTests.Harness

    private let model = FakeLanguageModel(concepts: [
        ("Kim", "person", "Kim"), ("Lea", "person", "Lea"), ("Paul", "person", "Paul"), ("Isar", "place", "Isar"),
        ("Flaucher", "place", "Flaucher"), ("Steuererklärung", "topic", "Steuererklärung"),
    ])

    private func id(_ kind: String, _ name: String) -> String {
        UnderstandingStore.conceptID(kind: kind, name: name)
    }

    private func think(_ harness: Harness, _ text: String) throws {
        let entry = try harness.files.createTypedEntry(text: text, createdAt: sampleDate)
        try harness.index.upsert(entry, transcript: nil)
    }

    /// Kim and Lea at the Isar and the Flaucher; the tax return on its own.
    private func understood() async throws -> Harness {
        let harness = try Harness(languageModel: model)
        try think(harness, "Mit Kim und Lea an der Isar gebadet.")
        try think(harness, "Lea und Kim am Flaucher, danach Eis.")
        try think(harness, "Steuererklärung endlich angefangen.")
        await harness.runUntilSettled()
        return harness
    }

    private func globe(of concept: String, in map: SpaceMap) -> SpaceGlobe? {
        map.globes.first { $0.members.contains { $0.conceptID == concept } }
    }

    @Test("once thoughts are understood, space has links, constellations and a place for every concept")
    func builds() async throws {
        let harness = try await understood()

        let links = try harness.spaceStore.links()
        #expect(links.contains(SpaceLink(id("person", "Kim"), id("person", "Lea"), sharedThoughts: 2, strength: 1)))
        let map = try harness.spaceStore.map()
        let concepts = try harness.understandings.concepts().map(\.id)
        #expect(Set(map.positions.keys) == Set(concepts))
        #expect(globe(of: id("person", "Kim"), in: map) != nil)
        #expect(globe(of: id("topic", "Steuererklärung"), in: map) == nil)
    }

    @Test("a new thought's concepts settle on the globe they share most with; placed words stay put")
    func settles() async throws {
        let harness = try await understood()
        let before = try harness.spaceStore.map()

        try think(harness, "Paul kam mit Lea zum Flaucher.")
        await harness.runUntilSettled()

        let after = try harness.spaceStore.map()
        for (concept, place) in before.positions { #expect(after.positions[concept] == place) }
        #expect(after.globes.map(\.centre) == before.globes.map(\.centre))
        let paul = try #require(globe(of: id("person", "Paul"), in: after))
        #expect(paul.id == globe(of: id("person", "Lea"), in: after)?.id)
    }

    @Test("rebuilding space works everything out again and reports its progress up to the end")
    func rebuilds() async throws {
        let harness = try await understood()
        try think(harness, "Paul kam mit Lea zum Flaucher.")
        await harness.runUntilSettled()
        let seen = Mutex<[Double]>([])

        try await harness.space.rebuild { value in seen.withLock { $0.append(value) } }

        let progress = seen.withLock { $0 }
        #expect(progress == progress.sorted())
        #expect(progress.first == 0)
        #expect(progress.last == 1)
        let map = try harness.spaceStore.map()
        #expect(Set(map.positions.keys) == Set(try harness.understandings.concepts().map(\.id)))
        #expect(globe(of: id("person", "Paul"), in: map) != nil)
    }

    @Test("the numbers come from config: with one link per concept, fewer links are kept")
    func configSteersLinks() async throws {
        let harness = try await understood()
        let before = try harness.spaceStore.links().count

        try ConfigEditor(database: harness.database).setSetting(SettingKeys.Space.linksPerConcept, to: .number(1))
        await harness.runner.runPending()

        #expect(try harness.spaceStore.links().count < before)
    }

    @Test("a concept that disappears takes its place with it; the others keep theirs")
    func conceptGone() async throws {
        let harness = try await understood()
        let before = try harness.spaceStore.map()
        let entry = try #require(try harness.index.recent(limit: 10).first { $0.text.hasPrefix("Steuererklärung") })

        try harness.files.discard(entry)
        try harness.index.remove(id: entry.id)
        await harness.runUntilSettled()

        let after = try harness.spaceStore.map()
        #expect(after.positions[id("topic", "Steuererklärung")] == nil)
        #expect(after.positions[id("person", "Kim")] == before.positions[id("person", "Kim")])
    }

    @Test("while space has no constellation yet, it is built again as soon as concepts link up")
    func buildsUntilAGlobe() async throws {
        let harness = try Harness(languageModel: model)
        try think(harness, "Steuererklärung endlich angefangen.")
        await harness.runUntilSettled()
        #expect(try harness.spaceStore.map().globes.isEmpty)

        try think(harness, "Mit Kim und Lea an der Isar gebadet.")
        await harness.runUntilSettled()

        let map = try harness.spaceStore.map()
        #expect(globe(of: id("person", "Kim"), in: map) != nil)
        #expect(globe(of: id("person", "Lea"), in: map)?.id == globe(of: id("person", "Kim"), in: map)?.id)
    }

    @Test("while space is being rebuilt, the pipeline's update doesn't wait for it")
    func updateDuringRebuild() async throws {
        let harness = try await understood()
        let computing = Mutex(false)
        let gate = DispatchSemaphore(value: 0)
        let timedOut = Mutex(false)
        let rebuilding = Task {
            try await harness.space.rebuild { value in
                // Holds the rebuild in the middle of its work, until the update below has returned.
                guard value > 0.2, value < 1, !computing.withLock({ $0 }) else { return }
                computing.withLock { $0 = true }
                if gate.wait(timeout: .now() + 10) == .timedOut { timedOut.withLock { $0 = true } }
            }
        }
        for _ in 0..<100_000 {
            guard !computing.withLock({ $0 }) else { break }
            await Task.yield()
        }
        #expect(computing.withLock { $0 })

        try await harness.space.update()

        #expect(!timedOut.withLock { $0 })
        gate.signal()
        try await rebuilding.value
    }

    @Test(
        "a space setting that isn't a whole number stops the update with a clear error, not a crash",
        arguments: [1e30, -1, 2.5])
    func invalidSetting(value: Double) async throws {
        let harness = try await understood()
        try ConfigEditor(database: harness.database).setSetting(SettingKeys.Space.linksPerConcept, to: .number(value))

        await #expect(throws: SettingsError.self) { try await harness.space.update() }
    }

    @Test("when the settings allow no constellation, words on their own aren't moved by every new thought")
    func noGlobePossible() async throws {
        let harness = try Harness(languageModel: model)
        try ConfigEditor(database: harness.database).setSetting(
            SettingKeys.Space.constellationPasses, to: .number(0))
        try think(harness, "Mit Kim und Lea an der Isar gebadet.")
        await harness.runUntilSettled()
        let before = try harness.spaceStore.map()
        #expect(before.globes.isEmpty)

        try think(harness, "Paul kam mit Lea zum Flaucher.")
        await harness.runUntilSettled()

        let after = try harness.spaceStore.map()
        for (concept, place) in before.positions { #expect(after.positions[concept] == place) }
    }

    @Test("without any concepts, space stays empty")
    func empty() async throws {
        let harness = try Harness()
        try think(harness, "Nur ein kurzer Gedanke ohne Modell.")
        await harness.runUntilSettled()

        #expect(try harness.spaceStore.map() == SpaceMap())
        #expect(try harness.spaceStore.links().isEmpty)
    }
}
