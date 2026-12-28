import Foundation
import HealthKit
import IronroadCore

/// Some finished workouts, and how far that takes the reading of Health.
struct WatchOutingBatch: Sendable {
    let workouts: [RecordedCardioWorkout]
    let anchor: Data?
}

enum WatchOutingReadError: Error, Equatable {
    /// The Watch is locked, so Health does not open. Nothing is wrong.
    case locked
    /// The saved place makes no sense; read again from the start line.
    case anchorUnreadable
    case failed
}

/// The seam `WatchOutingStore` reads Health through, so its tests need no
/// Health store. The one production conformer is `HealthKitOutingReader`.
@MainActor
protocol WatchOutingReading: AnyObject {
    /// Whether Health has something to ask the player.
    func shouldAsk() async -> Bool
    func ask() async throws
    /// Every workout after `anchor`, then each new one while it is listened to.
    func batches(after anchor: Data?) -> AsyncThrowingStream<WatchOutingBatch, any Error>
}

/// Reads recorded workouts from Health on the Watch, and nothing else: no
/// heart rate, and nothing written.
@MainActor
final class HealthKitOutingReader: WatchOutingReading {
    /// Cycling power is read because the iPhone sends it with a ride, and the
    /// two must send the same figures.
    static let readTypes: Set<HKObjectType> = [HKObjectType.workoutType(), HKQuantityType(.cyclingPower)]

    private let store: HKHealthStore

    init(store: HKHealthStore = HKHealthStore()) { self.store = store }

    func shouldAsk() async -> Bool {
        (try? await store.statusForAuthorizationRequest(toShare: [], read: Self.readTypes)) != .unnecessary
    }

    func ask() async throws {
        try await store.requestAuthorization(toShare: [], read: Self.readTypes)
    }

    /// One query with its update handler, so an outing Health hands over a few
    /// seconds late is still caught. It has no predicate: the start line is
    /// checked against an outing's end in the store. Deletions are ignored,
    /// because Health also purges old workouts from the Watch.
    func batches(after anchor: Data?) -> AsyncThrowingStream<WatchOutingBatch, any Error> {
        let store = store
        return AsyncThrowingStream { continuation in
            let start: HKQueryAnchor?
            do {
                start = try anchor.map(Self.anchor)
            } catch {
                continuation.finish(throwing: WatchOutingReadError.anchorUnreadable)
                return
            }
            let take: @Sendable (HKAnchoredObjectQuery, [HKSample]?, [HKDeletedObject]?, HKQueryAnchor?, (any Error)?) -> Void = {
                _, samples, _, reached, error in
                if let error {
                    continuation.finish(throwing: Self.readError(error))
                } else {
                    continuation.yield(Self.batch(samples ?? [], reached))
                }
            }
            let query = HKAnchoredObjectQuery(type: .workoutType(), predicate: nil, anchor: start,
                                              limit: HKObjectQueryNoLimit, resultsHandler: take)
            query.updateHandler = take
            continuation.onTermination = { _ in store.stop(query) }
            store.execute(query)
        }
    }

    nonisolated static func batch(_ samples: [HKSample], _ reached: HKQueryAnchor?) -> WatchOutingBatch {
        .init(workouts: samples.compactMap { ($0 as? HKWorkout).flatMap { isSentByItself($0.metadata, source: $0.sourceRevision.source.bundleIdentifier) ? nil : HealthWorkoutMapping.workout(from: $0) } },
              anchor: reached.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) })
    }

    /// One that Ironroad recorded, here or on the iPhone, which sends it with
    /// its own time standing still left out. Health can hand it over a moment
    /// before that, and the first to reach the server is the one it pays.
    nonisolated static func isSentByItself(_ metadata: [String: Any]?, source: String) -> Bool {
        metadata?[HKMetadataKeyExternalUUID] != nil && source.hasPrefix("uk.co.ollie.ironroad")
    }

    nonisolated static func readError(_ error: any Error) -> WatchOutingReadError {
        (error as? HKError)?.code == .errorDatabaseInaccessible ? .locked : .failed
    }

    nonisolated static func anchor(_ data: Data) throws -> HKQueryAnchor {
        guard let anchor = try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data) else {
            throw WatchOutingReadError.anchorUnreadable
        }
        return anchor
    }
}
