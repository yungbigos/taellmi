import Features
import Testing

@Suite("Rebuild space in settings → general")
struct SpaceSettingsModelTests {
    struct FakeRebuild: SpaceRebuilding {
        var steps: [Double] = [0, 0.4, 1]
        var fails = false

        func rebuild() -> AsyncThrowingStream<Double, any Error> {
            AsyncThrowingStream { continuation in
                for step in steps { continuation.yield(step) }
                continuation.finish(throwing: fails ? CancellationError() : nil)
            }
        }
    }

    /// Holds the rebuild open until told to finish, so the state in between can be looked at.
    final class HeldRebuild: SpaceRebuilding, Sendable {
        let stream: AsyncThrowingStream<Double, any Error>
        let continuation: AsyncThrowingStream<Double, any Error>.Continuation

        init() {
            (stream, continuation) = AsyncThrowingStream.makeStream()
        }

        func rebuild() -> AsyncThrowingStream<Double, any Error> { stream }
    }

    @Test("before anything happens, nothing is shown")
    func idle() {
        let model = SpaceSettingsModel(rebuilder: FakeRebuild())
        #expect(model.state == .idle)
        #expect(!model.isRebuilding)
    }

    @Test("rebuilding shows its progress, then that it is done")
    func rebuilds() async {
        let held = HeldRebuild()
        let model = SpaceSettingsModel(rebuilder: held)

        let running = Task { await model.rebuild() }
        held.continuation.yield(0.4)
        for _ in 0..<100_000 {
            guard model.state == .idle || model.state == .rebuilding(0) else { break }
            await Task.yield()
        }
        #expect(model.state == .rebuilding(0.4))
        #expect(model.isRebuilding)

        held.continuation.finish()
        await running.value
        #expect(model.state == .rebuilt)
        #expect(!model.isRebuilding)
    }

    @Test("a rebuild that fails says so, and can be tried again")
    func fails() async {
        let model = SpaceSettingsModel(rebuilder: FakeRebuild(fails: true))

        await model.rebuild()

        #expect(model.state == .failed)
        #expect(!model.isRebuilding)
    }

    @Test("pressing again while it runs starts no second rebuild")
    func once() async {
        let held = HeldRebuild()
        let model = SpaceSettingsModel(rebuilder: held)
        let running = Task { await model.rebuild() }
        for _ in 0..<100_000 {
            guard !model.isRebuilding else { break }
            await Task.yield()
        }
        #expect(model.isRebuilding)

        await model.rebuild()
        #expect(model.isRebuilding)

        held.continuation.finish()
        await running.value
        #expect(model.state == .rebuilt)
    }
}
