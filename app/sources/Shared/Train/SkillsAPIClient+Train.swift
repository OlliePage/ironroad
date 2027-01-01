import Foundation
import IronroadCore

/// Why the server would not take a finished workout. None of these says the
/// workout is lost: the phone keeps it through every one of them.
enum LoggedWorkoutRefusal: Error, Equatable, Sendable {
    /// The server is not logging workouts for this player yet.
    case notOpenToThisPlayer
    /// Another app, or another device, has already put it in the Log.
    case alreadyInLog(AlreadyInLogPayload)
    /// This workout's name is known to the server with other sets in it.
    case conflict
    /// The name of the field the server would not have, where it gave one.
    case invalid(reason: String?)
    case tooLarge
}

/// The Train routes. The Watch's complication compiles only the base file.
extension SkillsAPIClient {
    var canUseRookService: Bool {
        guard let url = readRequest(path: ["train"]).url, let host = url.host else { return false }
        return url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host))
    }

    func rookOffer(_ request: RookOfferRequest) async throws -> RookWager {
        guard canUseRookService else { throw URLError(.unsupportedURL) }
        return try await sendAPI(try writeRequest(path: ["train", "rook", "offer"], method: "POST", body: request), as: RookWager.self)
    }

    func rookDecision(_ request: RookDecisionRequest) async throws -> RookWager {
        guard canUseRookService else { throw URLError(.unsupportedURL) }
        return try await sendAPI(try writeRequest(path: ["train", "rook", "decision"], method: "POST", body: request), as: RookWager.self)
    }

    func rookWager(workoutID: String) async throws -> RookWager {
        guard canUseRookService, UUID(uuidString: workoutID)?.uuidString.lowercased() == workoutID else {
            throw URLError(.unsupportedURL)
        }
        return try await read(["train", "rook", workoutID], [], energy: nil, patience: 6)
    }

    func trainHome(energy: RecoveryEnergyXPTier?, timeZone: String) async throws -> TrainHomePayload {
        try await read(["train"], [.init(name: "timeZone", value: timeZone)], energy: energy)
    }

    /// Throws `XPForecastRoutineIsGone` for a routine that has been deleted.
    /// `patience` is how long to wait for a word from the server, where that is
    /// less than usual.
    func trainStart(routineID: String, energy: RecoveryEnergyXPTier?, patience: TimeInterval? = nil) async throws -> TrainStartPayload {
        try await read(["train", "routines", routineID], [], energy: energy, patience: patience)
    }

    /// The same for a plan, with the changes made for its day.
    func trainStart(planID: String, energy: RecoveryEnergyXPTier?, patience: TimeInterval? = nil) async throws -> TrainStartPayload {
        try await read(["train", "plans", planID], [], energy: energy, patience: patience)
    }

    /// The same for a workout already done, to do it again.
    func trainStart(pastSessionID: String, energy: RecoveryEnergyXPTier?) async throws -> TrainStartPayload {
        try await read(["train", "past", pastSessionID], [], energy: energy)
    }

    /// The figures each set is priced with, for one instant of a workout.
    func trainFigures(ids: [String], startedAt: Date, at: Date,
                      energy: RecoveryEnergyXPTier?) async throws -> TrainFiguresPayload {
        try await read(["train", "figures"], [
            .init(name: "ids", value: ids.joined(separator: ",")),
            .init(name: "startedAt", value: try Self.instant(startedAt)),
            .init(name: "at", value: try Self.instant(at)),
        ], energy: energy)
    }

    /// Every exercise a workout may take.
    func trainExercises() async throws -> TrainExerciseListPayload { try await read(["train", "exercises"], [], energy: nil) }

    /// Which apps' workouts count for this player.
    func workoutSources() async throws -> WorkoutSourcesPayload {
        try await read(["workout-sources"], [], energy: nil)
    }

    func setHevy(isOn: Bool) async throws -> WorkoutSourcesPayload {
        try await sendAPI(try writeRequest(path: ["workout-sources"], method: "PUT", body: WorkoutSourcesRequest(hevyIsOn: isOn)),
                          as: WorkoutSourcesPayload.self)
    }

    /// Sends a finished workout as the exact bytes it was kept as, so that a
    /// second try is the same workout to the server.
    /// Older servers reject unknown fields. Strip them in release order,
    /// also reproducing the downgraded bytes after a lost receipt.
    func saveLoggedWorkout(body: Data) async throws -> LoggedWorkoutReceipt {
        var attempt = body
        while true {
            do { return try await sendLoggedWorkout(body: attempt) } catch let refusal as LoggedWorkoutRefusal
                where refusal == .invalid(reason: nil) || refusal == .conflict {
                guard let plain = LoggedWorkoutSubmission.withoutRookPractice(attempt)
                    ?? LoggedWorkoutSubmission.withoutLeftOut(attempt) else { throw refusal }
                attempt = plain
            }
        }
    }

    private func sendLoggedWorkout(body: Data) async throws -> LoggedWorkoutReceipt {
        var request = try writeRequest(path: ["train", "workouts"], method: "POST", body: nil as LoggedWorkoutSubmission?)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let data: Data, response: URLResponse
        do { (data, response) = try await transport(request) } catch { throw SkillsAPIError.transport }
        guard let http = response as? HTTPURLResponse else { throw SkillsAPIError.malformedResponse }
        // Read here, because the other routes' answers to these statuses are
        // about a key, a fight or an Energy claim.
        switch http.statusCode {
        case 200..<300: break
        case 400:
            struct Refusal: Decodable { struct Failure: Decodable { let reason: String? }; let error: Failure }
            throw LoggedWorkoutRefusal.invalid(reason: (try? JSONDecoder().decode(Refusal.self, from: data))?.error.reason)
        case 401: throw SkillsAPIError.unauthorised
        case 403: throw LoggedWorkoutRefusal.notOpenToThisPlayer
        case 409:
            if let already = try? APIJSONCoding.decode(AlreadyInLogPayload.self, from: data),
               already.error.code == "already_in_log" { throw LoggedWorkoutRefusal.alreadyInLog(already) }
            throw LoggedWorkoutRefusal.conflict
        case 413: throw LoggedWorkoutRefusal.tooLarge
        default: throw SkillsAPIError.server(status: http.statusCode)
        }
        do { return try APIJSONCoding.decode(LoggedWorkoutReceipt.self, from: data) }
        catch { throw SkillsAPIError.malformedResponse }
    }

    private func read<Value: Decodable & Sendable>(_ path: [String], _ items: [URLQueryItem],
                                                   energy: RecoveryEnergyXPTier?, patience: TimeInterval? = nil) async throws -> Value {
        var request = readRequest(path: path)
        if let patience { request.timeoutInterval = patience }
        let items = items + (energy.map { [URLQueryItem(name: "energy", value: $0.rawValue)] } ?? [])
        request.url = items.isEmpty ? request.url : request.url?.appending(queryItems: items)
        return try await sendAPI(request, as: Value.self)
    }

    /// With its milliseconds, as bodies carry dates. The forecast's dates are
    /// whole seconds, and the figures would then be for another instant than
    /// the one that is saved.
    static func instant(_ date: Date) throws -> String {
        try JSONDecoder().decode(String.self, from: APIJSONCoding.encode(date))
    }
}
