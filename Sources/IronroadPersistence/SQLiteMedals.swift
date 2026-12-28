import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Who holds gold, silver and bronze. Nothing is stored: it is worked out from
/// every past effort each time it is asked, so a run deleted from the Log moves
/// the others up at the next look.
extension SQLiteActivityTrackStore {
    public func medals(among entryIDs: [String], for user: UserID) async throws -> [String: [MedalHolder]] {
        guard !entryIDs.isEmpty else { return [:] }
        return try await database.writer.read { db in
            let asked = Set(entryIDs)
            return try ActivityType.allCases.filter { !medalKinds(of: $0).isEmpty }
                .flatMap { medalHolders($0, try readPastEfforts($0, in: db, for: user)) }
                .sorted { $0.medal.place < $1.medal.place }
                .reduce(into: [:]) { found, holder in
                    // A run Hevy has as well is in the workout's row, and may have one of its own.
                    for id in Set([holder.effort.workoutID, holder.effort.id]) where asked.contains(id) { found[id, default: []].append(holder) }
                }
        }
    }

    public func win(ofActivity id: String, _ activity: ActivityType, for user: UserID) async throws -> MedalWin? {
        try await database.writer.read { db in
            let efforts = try readPastEfforts(activity, in: db, for: user)
            for kind in medalKinds(of: activity) {
                let kept = medalEfforts(efforts, kind)
                if let effort = kept.first(where: { $0.id == id }) { return Medals(kept, kind: kind).win(ofWorkout: effort.workoutID) }
            }
            return nil
        }
    }
}

/// Every medal there is for one activity.
func medalHolders(_ activity: ActivityType, _ efforts: [PastEffort]) -> [MedalHolder] {
    medalKinds(of: activity).flatMap { Medals(medalEfforts(efforts, $0), kind: $0).all }
}

/// Those of one kind, as medals are given to them: an entry in the Log never holds two at one distance.
func medalEfforts(_ efforts: [PastEffort], _ kind: MedalKind) -> [MedalEffort] {
    efforts.filter { !$0.isDeleted && kind != ($0.isIndoor == true ? .outdoorCycling : .indoorCycling) }
        .map { MedalEffort(id: $0.id, workoutID: $0.entryID, startedAt: Date(timeIntervalSince1970: $0.startedAt),
                           raceSeconds: $0.raceSeconds, metres: $0.metres) }
}

/// Two for a ride, indoors and out.
private func medalKinds(of activity: ActivityType) -> [MedalKind] {
    let outdoors = MedalKind(activity, isIndoor: false), indoors = MedalKind(activity, isIndoor: true)
    return [outdoors, indoors == outdoors ? nil : indoors].compactMap { $0 }
}
