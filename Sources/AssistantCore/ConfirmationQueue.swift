import Foundation
import Observation

/// Holds each risky action until the user answers. The model may ask for several at once.
@MainActor @Observable
public final class ConfirmationQueue {
    private var waiting: [(id: UUID, request: ConfirmationRequest, answer: CheckedContinuation<Bool, Never>)] = []

    public init() {}

    public var current: ConfirmationRequest? { waiting.first?.request }
    public var currentID: UUID? { waiting.first?.id }

    /// Suspends until the user answers. Cancelling the task counts as a no.
    public func ask(_ request: ConfirmationRequest) async -> Bool {
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled { continuation.resume(returning: false) }
                else { waiting.append((id, request, continuation)) }
            }
        } onCancel: {
            Task { @MainActor in self.finish(id, with: false) }
        }
    }

    /// Answers the request the user saw. A late click never reaches the next one.
    public func answer(_ accepted: Bool, for id: UUID) { finish(id, with: accepted) }

    private func finish(_ id: UUID, with accepted: Bool) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).answer.resume(returning: accepted)
    }
}
