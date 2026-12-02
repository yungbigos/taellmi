import Domain
import Features
import Foundation
import TestSupport
import Testing

@Suite("A spoken thought while it is transcribed")
struct TranscribingTests {
    @Test("an open spoken thought's details fill in once its words arrive")
    func detailFillsIn() async throws {
        let waiting = Entry(id: "v", createdAt: sampleDate, durationSeconds: 4, source: .voice, folder: "entries/v")
        let library = FakeLibrary(entries: [waiting])
        let model = ExploreViewModel(library: library, autosaveDelay: .zero, startView: .stack)
        await model.open(selecting: "v")
        #expect(model.detail?.entry.text == "")
        await library.transcribe("v", text: "Mit Kim telefoniert.")
        // The Archive change refreshes the window on its own.
        try await waitUntil { model.detail?.entry.text == "Mit Kim telefoniert." }
    }
}
