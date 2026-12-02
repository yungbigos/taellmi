import Foundation
import Observation

/// Works out space afresh in the background. Implemented in the composition root.
public protocol SpaceRebuilding: Sendable {
    /// Starts a rebuild; yields its progress 0…1 and finishes when it is done.
    func rebuild() -> AsyncThrowingStream<Double, any Error>
}

/// "rebuild space" in settings → general (ADR 0017): the only way constellations and positions change.
@Observable
public final class SpaceSettingsModel {
    public enum State: Equatable, Sendable {
        case idle
        case rebuilding(Double)
        case rebuilt
        case failed
    }

    public private(set) var state: State = .idle
    @ObservationIgnored private let rebuilder: any SpaceRebuilding

    public init(rebuilder: any SpaceRebuilding) {
        self.rebuilder = rebuilder
    }

    public var isRebuilding: Bool {
        if case .rebuilding = state { return true }
        return false
    }

    public func rebuild() async {
        guard !isRebuilding else { return }
        state = .rebuilding(0)
        do {
            for try await progress in rebuilder.rebuild() { state = .rebuilding(progress) }
            state = .rebuilt
        } catch {
            state = .failed
        }
    }
}
