import Foundation
import HealthKit
import IronroadCore

/// Heart rate while a workout recorded here is going, from whatever is
/// connected: earphones or a chest strap. It is read from that workout alone
/// (`HeartRateQueryScanTests`), shown, and never sent or kept.
@available(iOS 26.0, *)
@MainActor
final class SessionHeartRateSource: NSObject, HeartRateSource {
    nonisolated static let type = HKQuantityType(.heartRate)

    /// The run being heard. Each run asks for a stream of its own.
    private var voice: AsyncStream<HeartRateReading>.Continuation?

    func readings() -> AsyncStream<HeartRateReading> {
        voice?.finish()
        let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)
        self.voice = voice
        return stream
    }

    private func say(_ reading: HeartRateReading) { voice?.yield(reading) }
}

@available(iOS 26.0, *)
extension SessionHeartRateSource: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        guard collectedTypes.contains(Self.type), let figures = workoutBuilder.statistics(for: Self.type),
              let beats = figures.mostRecentQuantity()?.doubleValue(for: .count().unitDivided(by: .minute())),
              let at = figures.mostRecentQuantityDateInterval()?.end else { return }
        Task { @MainActor in say(HeartRateReading(beats: beats, at: at)) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
