import Foundation
import IronroadCore

/// The server would not keep a run's track, for good. The run itself is paid.
struct TrackRefused: Error, Equatable {
    let status: Int
}

/// The routes of a recorded run. The Watch's complication compiles only the base file.
extension SkillsAPIClient {
    /// One page of earlier runs or walks, newest first.
    func activityHistory(kind: ActivityType, limit: Int = RunHistoryPayload.defaultLimit, before: String? = nil) async throws -> RunHistoryPayload {
        var request = readRequest(path: ["activities", "history"])
        request.url?.append(queryItems: [.init(name: "kind", value: kind.rawValue), .init(name: "limit", value: String(limit))]
            + (before.map { [.init(name: "before", value: $0)] } ?? []))
        return try await sendAPI(request, as: RunHistoryPayload.self)
    }

    func activityTrack(recordID: String) async throws -> ActivityTrackPayload {
        try await sendAPI(readRequest(path: ["activities", "track", recordID]), as: ActivityTrackPayload.self)
    }

    /// Throws `TrackRefused` when asking again would bring the same answer.
    func saveActivityTrack(_ track: ActivityTrackSubmission) async throws {
        var request = try writeRequest(path: ["activities", "track"], method: "POST", body: track)
        if let target = ActivityTrackSubmission.header(track.target) {
            request.setValue(target, forHTTPHeaderField: ActivityTrackSubmission.targetHeader)
        }
        request.setValue(track.rowMeetingID?.uuidString, forHTTPHeaderField: ActivityTrackSubmission.rowMeetingHeader)
        request.setValue(track.wonBy?.rawValue, forHTTPHeaderField: ActivityTrackSubmission.raceHeader)
        let response: URLResponse
        // The answer has no body.
        do { (_, response) = try await transport(request) } catch { throw SkillsAPIError.transport }
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw SkillsAPIError.malformedResponse }
        if (200..<300).contains(status) { return }
        // The key may have been changed since the run was sent, and the next one be known.
        if status == 401 || status == 403 { throw SkillsAPIError.unauthorised }
        if status == 408 || status == 429 || status >= 500 { throw SkillsAPIError.server(status: status) }
        throw TrackRefused(status: status)
    }

    /// Who won runs that the server has already. False where it did not take
    /// them, as one from before it could keep that does not, and then they stay on the device.
    func keepRaces(_ races: [RaceWinnersSubmission.Race]) async -> Bool {
        guard let request = try? writeRequest(path: ["activities", "races"], method: "POST", body: RaceWinnersSubmission(races: races)),
              let (_, response) = try? await transport(request), let status = (response as? HTTPURLResponse)?.statusCode else { return false }
        return (200..<300).contains(status)
    }

    /// What a run is paid by at this instant.
    func trainPlayerFigures(startedAt: Date, at: Date) async throws -> TrainPlayerFigures {
        var request = readRequest(path: ["train", "figures"])
        request.url?.append(queryItems: [.init(name: "startedAt", value: try Self.instant(startedAt)), .init(name: "at", value: try Self.instant(at))])
        return try await sendAPI(request, as: TrainFiguresPayload.self).player
    }
}
