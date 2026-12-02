import Config
import Persistence
import Pipeline
import TestSupport
import Testing

@testable import AppComposition

@Suite("rebuild space from settings")
struct LiveSpaceRebuildTests {
    @Test("the rebuild passes its progress on, up to the end")
    func progress() async throws {
        let database = try makeSeededDatabase()
        let builder = SpaceBuilder(store: SpaceStore(database: database), settings: SettingsStore(database: database))

        var seen: [Double] = []
        for try await value in LiveSpaceRebuild(builder: builder).rebuild() { seen.append(value) }

        #expect(seen.first == 0)
        #expect(seen.last == 1)
        #expect(seen == seen.sorted())
    }

    @Test("a failing rebuild ends the progress with the error")
    func failure() async throws {
        // Without config there are no space settings to read.
        let database = try makeDatabase()
        let builder = SpaceBuilder(store: SpaceStore(database: database), settings: SettingsStore(database: database))

        await #expect(throws: SettingsError.self) {
            for try await _ in LiveSpaceRebuild(builder: builder).rebuild() {}
        }
    }
}
