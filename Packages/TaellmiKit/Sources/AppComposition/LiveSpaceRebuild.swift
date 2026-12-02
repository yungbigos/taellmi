import Features
import Foundation
import Pipeline

/// Runs "rebuild space" in the background at `.utility` and passes its progress on.
nonisolated struct LiveSpaceRebuild: SpaceRebuilding {
    let builder: SpaceBuilder

    func rebuild() -> AsyncThrowingStream<Double, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Double.self)
        let builder = builder
        let work = Task.detached(priority: .utility) {
            do {
                try await builder.rebuild { continuation.yield($0) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in work.cancel() }
        return stream
    }
}
