import CoreLocation
import Foundation
import HealthKit
import IronroadCore

/// Reads the way that an earlier run went, so that its road can be drawn before you have run it again.
protocol SavedRouteReading: Sendable {
    /// In metres from `origin`, so that two runs lie on the same ground. Nil when there is none, or it may not be read.
    func route(of run: RunHistoryItem, from origin: RoutePlace) async -> [RouteFix]?
}

/// The routes that this app put in Apple Health itself, which it may always read back. It asks for no permission of its own:
/// another app's route is simply not there. Nothing it reads leaves this device or is written down.
struct HealthRouteReader: SavedRouteReading {
    func route(of run: RunHistoryItem, from origin: RoutePlace) async -> [RouteFix]? {
        guard HKHealthStore.isHealthDataAvailable(), let id = HealthRunTrack.workoutID(of: run) else { return nil }
        let store = HKHealthStore()
        do {
            let found = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [], limit: 1)
            guard let workout = try await found.result(for: store).first else { return nil }
            let lines = HKSampleQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))],
                                                sortDescriptors: [SortDescriptor(\.startDate)])
            var fixes: [RouteFix] = []
            for line in try await lines.result(for: store) {
                for try await location in HKWorkoutRouteQueryDescriptor(line).results(for: store) {
                    let place = RoutePlace(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
                    let metres = origin.metres(to: place)
                    fixes.append(RouteFix(at: location.timestamp, east: metres.east, north: metres.north, accuracy: location.horizontalAccuracy,
                                          speed: location.speed >= 0 ? location.speed : nil))
                }
            }
            return fixes.isEmpty ? nil : fixes
        } catch {
            return nil
        }
    }
}
