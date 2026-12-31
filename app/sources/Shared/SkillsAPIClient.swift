import IronroadCore
import Foundation

enum SkillsAPIError: Error, LocalizedError, Equatable {
    case notConfigured
    case writeNotConfigured
    case unauthorised
    case conflict
    case stale
    case invalidRequest
    case server(status: Int)
    case transport
    case malformedResponse
    case replayMismatch
    case fightRetired
    /// `GET /diaries` answered `diaries_unavailable`: the server has
    /// `DIARIES_ENABLED` off. Distinct from `.server(status: 503)` so the
    /// phone can hide the Achievements switch rather than show a broken
    /// screen (spec §4).
    case diariesDisabled

    var isNotConfigured: Bool { self == .notConfigured }

    /// View models keep only the message text, so screens compare it to
    /// recognise the one case that deserves the connect prompt.
    static func isNotConfiguredMessage(_ message: String?) -> Bool {
        message != nil && message == SkillsAPIError.notConfigured.errorDescription
    }

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            ConnectionCopy.notConnected
        case .writeNotConfigured:
            ConnectionCopy.needsFullAccess(to: "use Energy and equipment actions")
        case .unauthorised:
            ConnectionCopy.notSignedIn
        case .conflict:
            "This Energy XP result conflicts with an outcome already stored by the server."
        case .stale:
            "Energy changed while XP was being finalized. Refreshing will safely retry it."
        case .invalidRequest:
            "The server rejected an invalid Energy XP claim. No XP adjustment was applied."
        case .server(let status):
            "The server returned an error (HTTP \(status))."
        case .transport:
            "Couldn't reach the server."
        case .malformedResponse:
            "The server's response couldn't be read."
        case .replayMismatch:
            "The server's replay disagrees with this fight. Nothing was recorded."
        case .fightRetired:
            // Finishing a fight, 410 means either fight_rules_retired or
            // fight_abandoned; this copy is true of both.
            "This fight can no longer be finished, so nothing was recorded. Start a new one."
        case .diariesDisabled:
            "The diaries are not switched on yet."
        }
    }
}

/// The one shape every diary route's error body can carry
/// (`WebhookRouter.apiError`): `{"error":{"code": "…", …}}`. Decoded only to
/// tell `diaries_unavailable` (the feature is off) apart from any other 503,
/// and the forecast's `too_many_plans` from any other 409.
private struct DiaryAPIErrorEnvelope: Decodable {
    struct Body: Decodable { let code: String }
    let error: Body
}

/// Only these lamp responses prove the request wrote nothing. A generic 409
/// can instead mean an existing ID/body conflict and must remain unresolved.
enum LampSpendRefusal: Error, Sendable, Equatable {
    case insufficientHeld, skillAtMaximumLevel, invalidRequest
}
private struct LampSpendErrorEnvelope: Decodable {
    struct Body: Decodable { let code: String }
    let error: Body
}

/// A refusal from `PUT /bag/worn/:slot`. The server owns the wear rules, so
/// the phone shows its sentence ("Needs Endurance 25.") instead of a generic
/// conflict message.
struct WearRefusal: Error, Equatable, LocalizedError {
    let code: String
    let message: String
    var errorDescription: String? { message }
}
private struct WearErrorEnvelope: Decodable {
    struct Body: Decodable { let code: String; let message: String? }
    let error: Body
}

/// `POST /fights` answers 409 for exactly one reason, that another encounter is
/// still open, and 410 for exactly one, that this boss is already beaten. Both
/// are results rather than `SkillsAPIError` cases: the caller resumes the first,
/// and the error's words for a 410 are about a fight that was being finished.
enum FightOpenResult: Sendable, Equatable {
    case opened(FightTicketPayload)
    case encounterOpen
    case bossDefeated
    /// 404: nothing of that kind waits there, for a fight or a knock-out since
    /// has ended the walk it was met on.
    case notMet
}

/// `GET /fights/open` answers 400 for exactly one reason, that the open fight
/// was started under newer rules than this build plays. Its own type, because
/// the words `SkillsAPIError` has for a 400 are about an Energy claim.
struct FightNeedsNewerApp: Error, Equatable, LocalizedError {
    var errorDescription: String? { FightCopy.needsNewerApp }
}

/// `POST /fights/{id}/plays` answers 400 when it cannot read the plays, as a
/// server put back to before one of them existed does. Its own type for the
/// same reason.
struct FightNotRecorded: Error, Equatable, LocalizedError {
    var errorDescription: String? { FightCopy.notRecorded }
}

/// The server holds other plays of an open fight than this phone does, or the
/// bag no longer has what was used in them. What the server holds is the fight.
struct FightPlaysNotKept: Error, Equatable, LocalizedError {
    var errorDescription: String? { FightCopy.playsNotKept }
}

/// `POST /forecast/plans` answers 409 for two reasons: the routines have never
/// been read, which stays `SkillsAPIError.conflict`, and the plan holds as many
/// sessions as it can, which is this.
struct XPForecastPlanIsFull: Error {}

/// The forecast answers 404 for a plan that has gone, which stays
/// `.server(status: 404)`, and for a routine that has, which is this.
struct XPForecastRoutineIsGone: Error {}

/// `PUT /energy/snapshots/{id}` answers 409 for a body that has changed, which
/// stays `SkillsAPIError.conflict`, and when another of the player's devices
/// keeps their Energy, which is this.
struct EnergyKeptElsewhere: Error {}

struct SkillsAPIClient: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private let baseURL: URL
    private let readKey: String
    private let appWriteKey: String?
    let transport: Transport

    init(
        baseURL: URL,
        readKey: String,
        appWriteKey: String? = nil,
        session: URLSession = .shared,
        transport: Transport? = nil
    ) {
        self.baseURL = baseURL
        self.readKey = readKey
        self.appWriteKey = appWriteKey
        self.transport = transport ?? { try await session.serverData(for: $0) }
    }

    /// Tells one sign-in from the next. It may be kept, for it is not the key and does not give it away.
    var signInMark: String { String(SHA256.hexDigest(Array((appWriteKey ?? "").utf8)).prefix(16)) }

    func skills() async throws -> SkillsPayload {
        var request = readRequest(path: ["skills"])
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Decay-Forecast")
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Bests-Held")
        let payload = try await send(request, as: SkillsPayload.self)
        try ReadPayloadValidation.skills(payload)
        return payload
    }

    func workouts() async throws -> WorkoutListPayload {
        try await get(
            baseURL.appendingPathComponent("workouts"),
            as: WorkoutListPayload.self
        )
    }

    func workoutSync() async throws -> WorkoutSyncPayload {
        try await get(baseURL.appendingPathComponent("sync"), as: WorkoutSyncPayload.self)
    }

    func workout(id: String, frozenOriginal: Bool = false) async throws -> WorkoutDetailPayload {
        var url = baseURL.appendingPathComponent("workouts").appendingPathComponent(id)
        if frozenOriginal { url = url.appending(queryItems: [URLQueryItem(name: "history", value: "original")]) }
        return try await get(url, as: WorkoutDetailPayload.self)
    }

    func ledger(for skill: Skill, after: String? = nil, limit: Int = 100,
                includesDecay: Bool = true) async throws -> SkillLedgerPayload {
        var request = readRequest(path: [
            "skills", skill.rawValue, "ledger"
        ])
        request.url = request.url?.appending(queryItems: [
            URLQueryItem(name: "limit", value: String(limit))
        ])
        if let after { request.url = request.url?.appending(queryItems: [URLQueryItem(name: "after", value: after)]) }
        // This build renders Atrophy rows correctly (`nt-decay-warning-ux`,
        // blocker fix), so it opts in to receiving them.
        if includesDecay { request.setValue("1", forHTTPHeaderField: "X-Ironroad-Decay-Ledger") }
        return try await send(request, as: SkillLedgerPayload.self)
    }

    func equipment() async throws -> EquipmentStatePayload {
        try await get(
            baseURL.appendingPathComponent("equipment"),
            as: EquipmentStatePayload.self
        )
    }

    func updateEquipment(
        slot: EquipmentSlot,
        itemID: EquipmentItemID?,
        copyID: String? = nil
    ) async throws -> EquipmentStatePayload {
        guard let appWriteKey,
              !appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SkillsAPIError.writeNotConfigured }
        let url = baseURL
            .appendingPathComponent("equipment")
            .appendingPathComponent("slots")
            .appendingPathComponent(slot.rawValue)
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(appWriteKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        request.httpBody = try JSONEncoder().encode(
            EquipmentSlotUpdateRequest(itemID: itemID, copyID: copyID)
        )
        return try await send(request, as: EquipmentStatePayload.self)
    }

    /// `copyID` reaches the server as a raw path segment: `@` is a legal
    /// `pchar` under RFC 3986, so `appendingPathComponent` leaves it
    /// unescaped, which is what the discard route matches on.
    func discardEquipment(copyID: String) async throws -> EquipmentStatePayload {
        guard let appWriteKey,
              !appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SkillsAPIError.writeNotConfigured }
        let url = baseURL
            .appendingPathComponent("equipment")
            .appendingPathComponent("copies")
            .appendingPathComponent(copyID)
            .appendingPathComponent("discard")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(appWriteKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        return try await send(request, as: EquipmentStatePayload.self)
    }

    // MARK: Fights, bag and pile

    /// Issues the seed, which opens the encounter (decision 10). The header
    /// tells the server this build understands `409 encounter_open`; without
    /// it an older build is handed the open encounter back instead.
    /// `leg` is where the card opened, which is where a lost fight leaves the pile.
    func openFight(speciesID: String, leg: Int? = nil) async throws -> FightOpenResult {
        var request = try writeRequest(
            path: ["fights"], method: "POST", body: FightOpenRequest(speciesID: speciesID, leg: leg)
        )
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Encounters")
        request.setValue(Self.playableFightRules, forHTTPHeaderField: CombatRules.clientVersionHeader)
        do {
            return .opened(try await sendAPI(request, as: FightTicketPayload.self))
        } catch SkillsAPIError.conflict {
            return .encounterOpen
        } catch SkillsAPIError.fightRetired {
            return .bossDefeated
        } catch SkillsAPIError.server(status: 404) {
            return .notMet
        }
    }

    /// The unresolved encounter to resume, with its original seed and board,
    /// or nil when nothing is open. A server from before open encounters also
    /// answers 404 here, but it has no preview route either, so every den tap
    /// then fails: deploy the server before installing this phone build.
    /// The header says which rules this build plays, because the server hands
    /// back no fight the phone could not play: `FightNeedsNewerApp` instead.
    func openEncounter() async throws -> FightTicketPayload? {
        var request = try writeRequest(path: ["fights", "open"], method: "GET", body: nil as Data?)
        request.setValue(Self.playableFightRules, forHTTPHeaderField: CombatRules.clientVersionHeader)
        do {
            return try await sendAPI(request, as: FightTicketPayload.self)
        } catch SkillsAPIError.server(status: 404) {
            return nil
        } catch SkillsAPIError.invalidRequest {
            throw FightNeedsNewerApp()
        }
    }

    /// The encounter card's numbers before the player commits; no seed. Under
    /// the same rules the open would use, so the card matches the fight.
    func fightPreview(speciesID: String) async throws -> FightPreviewPayload {
        var request = readRequest(path: ["fights", "preview", speciesID])
        request.setValue(Self.playableFightRules, forHTTPHeaderField: CombatRules.clientVersionHeader)
        return try await sendAPI(request, as: FightPreviewPayload.self)
    }

    /// The newest fight rules this build's engine plays; the server opens no
    /// newer, and a server that has not deployed them still opens v2.
    static let playableFightRules = String(CombatRules.default.schemaVersion)

    /// Sends every play of an open fight so far. The server keeps those it does
    /// not hold yet, so sending the same ones again changes nothing.
    func keepFightPlays(fightID: Int64, plays: [FightPlay]) async throws {
        let request = try writeRequest(
            path: ["fights", String(fightID), "turns"], method: "PUT", body: FightTurnsPayload(plays: plays)
        )
        do {
            guard try await sendAPI(request, as: FightTurnsPayload.self).plays == plays else { throw FightPlaysNotKept() }
        } catch SkillsAPIError.invalidRequest {
            throw FightPlaysNotKept()
        }
    }

    func submitFight(fightID: Int64, plays: [FightPlay], fingerprint: String) async throws -> FightResultPayload {
        let request = try writeRequest(
            path: ["fights", String(fightID), "plays"], method: "POST",
            body: FightSubmitRequest(plays: plays, fingerprint: fingerprint)
        )
        do {
            return try await sendAPI(request, as: FightResultPayload.self)
        } catch SkillsAPIError.invalidRequest {
            throw FightNotRecorded()
        }
    }

    func fightRecords() async throws -> CompendiumPayload {
        try await sendAPI(readRequest(path: ["fights", "records"]), as: CompendiumPayload.self)
    }

    func watchCharacter() async throws -> WatchCharacterPayload {
        try await sendAPI(readRequest(path: ["watch", "character"]), as: WatchCharacterPayload.self)
    }

    func watchJourney() async throws -> JourneyStatePayload {
        try await sendAPI(readRequest(path: ["journey"]), as: JourneyStatePayload.self)
    }

    /// Where the avatar stands, what the player can spend, and the last spend
    /// ordinal the next spend must follow.
    func journey() async throws -> JourneyStatePayload {
        try await sendAPI(readRequest(path: ["journey"]), as: JourneyStatePayload.self)
    }

    /// The document `journey()`'s `regionDocument` names, as it was sent:
    /// `RegionDocumentFiles` checks and reads it.
    func regionDocument() async throws -> Data {
        let request = readRequest(path: ["journey", "region"])
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await transport(request)
        } catch {
            throw SkillsAPIError.transport
        }
        guard let http = response as? HTTPURLResponse else { throw SkillsAPIError.malformedResponse }
        switch http.statusCode {
        case 200: return data
        case 401, 403: throw SkillsAPIError.unauthorised
        default: throw SkillsAPIError.server(status: http.statusCode)
        }
    }

    /// Walks the road. Both refusals are 409, so the error code decides which;
    /// every refusal wrote nothing.
    func spendJourney(_ spend: JourneySpendRequest) async throws -> JourneySpendReply {
        let request = try writeRequest(path: ["journey", "spend"], method: "POST", body: spend)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch {
            throw SkillsAPIError.transport
        }
        guard let http = response as? HTTPURLResponse else { throw SkillsAPIError.malformedResponse }
        switch JourneySpendReply.read(status: http.statusCode, body: data) {
        case .success(let reply): return reply
        case .failure(.unauthorised): throw SkillsAPIError.unauthorised
        case .failure(.otherConflict): throw SkillsAPIError.conflict
        case .failure(.server(let status)): throw SkillsAPIError.server(status: status)
        case .failure(.malformed): throw SkillsAPIError.malformedResponse
        }
    }

    func shop() async throws -> ShopPayload {
        try await sendAPI(readRequest(path: ["shop"]), as: ShopPayload.self)
    }

    /// One trade at the merchant's stall. Anything thrown leaves it unknown
    /// whether it happened; every refusal wrote nothing.
    func trade(_ trade: ShopTrade) async throws -> ShopReply {
        let request = try writeRequest(path: ["shop", trade.kind.rawValue], method: "POST", body: trade.request)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch {
            throw SkillsAPIError.transport
        }
        guard let http = response as? HTTPURLResponse else { throw SkillsAPIError.malformedResponse }
        return try ShopReply.read(status: http.statusCode, body: data).get()
    }

    func watchQuests() async throws -> QuestsPayload {
        try await sendAPI(readRequest(path: ["quests"]), as: QuestsPayload.self)
    }

    /// `GET /skills/{skill}/lifts`. The route writes with
    /// `writeJSONEncodable`'s default encoder, the same as `/skills` and
    /// `/workouts`, so its dates are bare epoch-second numbers, not RFC
    /// 3339 strings — this decodes through the plain `get` helper, not
    /// `sendAPI`.
    func skillLifts(for skill: Skill) async throws -> SkillLiftsPayload {
        try await get(
            baseURL.appendingPathComponent("skills").appendingPathComponent(skill.rawValue).appendingPathComponent("lifts"),
            as: SkillLiftsPayload.self
        )
    }

    /// `GET /skills/{skill}/lifts/sessions?lift={key}`, the default decoder
    /// for the same reason as `skillLifts`.
    func liftSessions(for skill: Skill, key: String) async throws -> LiftSessionsPayload {
        let path = baseURL.appendingPathComponent("skills").appendingPathComponent(skill.rawValue)
            .appendingPathComponent("lifts").appendingPathComponent("sessions")
        guard var components = URLComponents(url: path, resolvingAgainstBaseURL: false) else {
            throw SkillsAPIError.malformedResponse
        }
        components.queryItems = [URLQueryItem(name: "lift", value: key)]
        guard let url = components.url else { throw SkillsAPIError.malformedResponse }
        return try await get(url, as: LiftSessionsPayload.self)
    }

    /// This route uses Foundation's default date encoding, like the lift records.
    func strengthStandards() async throws -> StrengthStandardsPayload {
        let payload = try await send(readRequest(path: ["strength-standards"]), as: StrengthStandardsPayload.self)
        try StrengthStandardsReadValidation.validate(payload)
        return payload
    }

    /// `GET /pets`. The route writes with the default encoder, so the default
    /// decoder reads its dates.
    func pets() async throws -> SkillPetsPayload {
        let payload = try await send(readRequest(path: ["pets"]), as: SkillPetsPayload.self)
        do { try PetCollection.validate(payload) } catch { throw SkillsAPIError.malformedResponse }
        return payload
    }

    /// `GET /item-log` (`it-collection-log`, re-briefed 2026-09-22): the
    /// OSRS-style "what have I obtained?" log. No dates in the payload, so
    /// the plain decoder `pets()` uses is enough.
    func itemLog() async throws -> ItemLogPayload {
        try await send(readRequest(path: ["item-log"]), as: ItemLogPayload.self)
    }

    func bag() async throws -> BagPayload {
        try await sendAPI(readRequest(path: ["bag"]), as: BagPayload.self)
    }

    func mixItems(_ request: ItemMixRequest) async throws -> ItemMixResponse {
        try await sendAPI(try writeRequest(path: ["bag", "mix"], method: "POST", body: request),
                          as: ItemMixResponse.self, identifiesMixRefusal: true)
    }

    func drink(_ request: ItemDrinkRequest) async throws -> ItemDrinkResponse {
        try await sendAPI(try writeRequest(path: ["bag", "drink"], method: "POST", body: request),
                          as: ItemDrinkResponse.self, identifiesMixRefusal: true)
    }

    func wear(itemID: String?, slot: WornSlot) async throws -> BagPayload {
        try await sendAPI(
            try writeRequest(path: ["bag", "worn", slot.rawValue], method: "PUT",
                             body: WornSlotUpdateRequest(itemID: itemID)),
            as: BagPayload.self, identifiesWearRefusal: true
        )
    }

    /// `POST /bag/repairs`: the bag, with the piece whole again. A refusal
    /// comes in the server's words, as a wear's does.
    func repair(_ request: GearRepairRequest) async throws -> BagPayload {
        try await sendAPI(try writeRequest(path: ["bag", "repairs"], method: "POST", body: request),
                          as: BagPayload.self, identifiesWearRefusal: true)
    }

    /// `GET /drops`. The route writes RFC 3339 dates, so it decodes through
    /// `sendAPI`; the plain `get` path would reject every bundle.
    func drops() async throws -> SessionDropsPayload {
        try await sendAPI(readRequest(path: ["drops"]), as: SessionDropsPayload.self)
    }

    /// `POST /drops/{workoutID}/open`. The server credits the bag at most
    /// once and answers a repeat with `duplicate: true` and the same items,
    /// so a retry after a lost response is safe. Its `409` (the workout's
    /// Energy result is not final yet) surfaces here as `.conflict`.
    func openDrop(workoutID: String) async throws -> OpenDropsResponse {
        try await sendAPI(
            try writeRequest(path: ["drops", workoutID, "open"], method: "POST", body: nil as Data?),
            as: OpenDropsResponse.self
        )
    }

    /// Rubs lamps. The request id makes a retry safe: the server replays an
    /// identical request rather than spending the lamps twice.
    func spendLamps(_ request: LampSpendRequest) async throws -> LampSpendResponse {
        try await sendAPI(
            try writeRequest(path: ["bag", "lamps", "spend"], method: "POST", body: request),
            as: LampSpendResponse.self, identifiesLampRefusal: true
        )
    }

    /// `GET /bag/whetstones`: the stones at work, and what they paid lately.
    func whetstones() async throws -> WhetstonesPayload {
        try await sendAPI(readRequest(path: ["bag", "whetstones"]), as: WhetstonesPayload.self)
    }

    /// The request id makes a retry safe, as a lamp's does.
    func useWhetstone(_ request: WhetstoneUseRequest) async throws -> WhetstoneUseResponse {
        try await sendAPI(try writeRequest(path: ["bag", "whetstones", "use"], method: "POST", body: request),
                          as: WhetstoneUseResponse.self, identifiesMixRefusal: true)
    }

    func pile() async throws -> PilePayload {
        try await sendAPI(readRequest(path: ["pile"]), as: PilePayload.self)
    }

    func recoverPile() async throws -> PilePayload {
        try await sendAPI(try writeRequest(path: ["pile", "recover"], method: "POST", body: nil as Data?),
                          as: PilePayload.self)
    }

    // MARK: - Diaries

    /// `GET /diaries`. Encoded with `APIJSONCoding` server-side (RFC 3339
    /// dates, like the fight routes), so this reads the raw response itself
    /// rather than going through `get`/`send`'s bare `JSONDecoder`, in order
    /// to tell a `diaries_unavailable` 503 (the feature switched off) apart
    /// from any other server error.
    func diaries() async throws -> DiariesPayload {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(readRequest(path: ["diaries"]))
        } catch {
            throw SkillsAPIError.transport
        }
        guard let http = response as? HTTPURLResponse else { throw SkillsAPIError.malformedResponse }
        switch http.statusCode {
        case 200..<300:
            break
        case 401, 403:
            throw SkillsAPIError.unauthorised
        case 503 where (try? APIJSONCoding.decode(DiaryAPIErrorEnvelope.self, from: data))?.error.code
                == "diaries_unavailable":
            throw SkillsAPIError.diariesDisabled
        default:
            throw SkillsAPIError.server(status: http.statusCode)
        }
        do {
            return try APIJSONCoding.decode(DiariesPayload.self, from: data)
        } catch {
            throw SkillsAPIError.malformedResponse
        }
    }

    /// `POST /diaries/tasks/{taskID}/strike`: ignores the task's current
    /// evidence. Returns the refreshed book, exactly as `restore` does.
    func diaryStrike(taskID: String) async throws -> DiariesPayload {
        try await sendAPI(
            try writeRequest(path: ["diaries", "tasks", taskID, "strike"], method: "POST", body: nil as Data?),
            as: DiariesPayload.self
        )
    }

    /// `POST /diaries/tasks/{taskID}/restore`: removes the task's most
    /// recent strike.
    func diaryRestore(taskID: String) async throws -> DiariesPayload {
        try await sendAPI(
            try writeRequest(path: ["diaries", "tasks", taskID, "restore"], method: "POST", body: nil as Data?),
            as: DiariesPayload.self
        )
    }

    /// `POST /diaries/{diary}/{tier}/claim`.
    func diaryClaim(diary: DiaryID, tier: DiaryTier) async throws -> DiaryRewardClaimReceipt {
        try await sendAPI(
            try writeRequest(path: ["diaries", diary.rawValue, tier.rawValue, "claim"], method: "POST",
                             body: nil as Data?),
            as: DiaryRewardClaimReceipt.self
        )
    }

    /// `POST /diaries/seen`: marks notices shown.
    func diarySeen(taskIDs: [String]) async throws -> DiaryAcknowledgementReceipt {
        try await sendAPI(
            try writeRequest(path: ["diaries", "seen"], method: "POST", body: DiaryAcknowledgement(taskIDs: taskIDs)),
            as: DiaryAcknowledgementReceipt.self
        )
    }

    /// `POST /diaries/outings`: the Health activity summaries the Hills,
    /// Water and Mobility diaries need (spec §4, plan Task 9) — runs, walks
    /// and hikes with ascent, swims, rows and paddles, yoga and the rest.
    /// The server is idempotent on `id`, so a retried batch after a lost
    /// response never double-counts.
    func diarySubmitOutings(_ outings: [DiaryOutingPayload]) async throws -> DiaryOutingReceipt {
        try await sendAPI(
            try writeRequest(path: ["diaries", "outings"], method: "POST",
                             body: DiaryOutingSubmission(outings: outings)),
            as: DiaryOutingReceipt.self
        )
    }

    // MARK: - XP Forecast

    /// `GET /forecast`: one period's plan beside no training. `energy` is
    /// today's tier as the phone knows it, sent only as an assumption.
    func xpForecast(from: Date, to: Date, timeZone: String, energy: RecoveryEnergyXPTier?) async throws -> XPForecastPayload {
        var items = [URLQueryItem(name: "from", value: Self.forecastDate(from)),
                     URLQueryItem(name: "to", value: Self.forecastDate(to)),
                     URLQueryItem(name: "timeZone", value: timeZone)]
        if let energy { items.append(URLQueryItem(name: "energy", value: energy.rawValue)) }
        var request = readRequest(path: ["forecast"])
        request.url = request.url?.appending(queryItems: items)
        return try await sendAPI(request, as: XPForecastPayload.self)
    }

    /// `GET /forecast/holding`: the player's own workouts, the skills each keeps
    /// from atrophy and the levels it would bring at `plannedAt`, and what is planned.
    func holdingWorkouts(plannedAt: Date? = nil, timeZone: String = "UTC", energy: RecoveryEnergyXPTier? = nil) async throws -> HoldingWorkoutsPayload {
        var items = [URLQueryItem(name: "timeZone", value: timeZone)]
        if let plannedAt { items.append(URLQueryItem(name: "plannedAt", value: Self.forecastDate(plannedAt))) }
        if let energy { items.append(URLQueryItem(name: "energy", value: energy.rawValue)) }
        var request = readRequest(path: ["forecast", "holding"])
        request.url = request.url?.appending(queryItems: items)
        return try await sendAPI(request, as: HoldingWorkoutsPayload.self)
    }

    /// `GET /forecast/routines`, or with `refresh` the write-scoped
    /// `POST /forecast/routines/refresh` that reads every page again.
    func xpForecastRoutines(plannedAt: Date?, weekStart: Date?, weekEnd: Date?, timeZone: String,
                            energy: RecoveryEnergyXPTier?, refresh: Bool) async throws -> XPForecastRoutineLibraryPayload {
        var items = [URLQueryItem(name: "timeZone", value: timeZone)]
        if let plannedAt { items.append(URLQueryItem(name: "plannedAt", value: Self.forecastDate(plannedAt))) }
        if let weekStart { items.append(URLQueryItem(name: "weekStart", value: Self.forecastDate(weekStart))) }
        if let weekEnd { items.append(URLQueryItem(name: "weekEnd", value: Self.forecastDate(weekEnd))) }
        if let energy { items.append(URLQueryItem(name: "energy", value: energy.rawValue)) }
        var request = refresh
            ? try writeRequest(path: ["forecast", "routines", "refresh"], method: "POST", body: nil as XPForecastPlanCreateRequest?)
            : readRequest(path: ["forecast", "routines"])
        request.url = request.url?.appending(queryItems: items)
        return try await sendAPI(request, as: XPForecastRoutineLibraryPayload.self)
    }

    /// `GET /forecast/past-sessions`: the latest of each session done in
    /// the last 90 days, with estimates for `plannedAt`. Servers from before
    /// past sessions answer 404.
    func xpForecastPastSessions(plannedAt: Date?, weekStart: Date?, weekEnd: Date?, timeZone: String,
                                energy: RecoveryEnergyXPTier?) async throws -> XPForecastPastSessionListPayload {
        var items = [URLQueryItem(name: "timeZone", value: timeZone)]
        if let plannedAt { items.append(URLQueryItem(name: "plannedAt", value: Self.forecastDate(plannedAt))) }
        if let weekStart { items.append(URLQueryItem(name: "weekStart", value: Self.forecastDate(weekStart))) }
        if let weekEnd { items.append(URLQueryItem(name: "weekEnd", value: Self.forecastDate(weekEnd))) }
        if let energy { items.append(URLQueryItem(name: "energy", value: energy.rawValue)) }
        var request = readRequest(path: ["forecast", "past-sessions"])
        request.url = request.url?.appending(queryItems: items)
        return try await sendAPI(request, as: XPForecastPastSessionListPayload.self)
    }

    /// One routine in full: from the library by `routineID`, a saved plan's
    /// own copy by `planID`, or a past workout by `pastSessionID`.
    func xpForecastRoutine(routineID: String?, planID: String?, pastSessionID: String? = nil, plannedAt: Date?,
                           timeZone: String, energy: RecoveryEnergyXPTier?) async throws -> XPForecastRoutineDetailPayload {
        let path = planID.map { ["forecast", "plans", $0, "routine"] }
            ?? pastSessionID.map { ["forecast", "past-sessions", $0] }
            ?? ["forecast", "routines", routineID ?? ""]
        var items = [URLQueryItem(name: "timeZone", value: timeZone)]
        if let plannedAt { items.append(URLQueryItem(name: "plannedAt", value: Self.forecastDate(plannedAt))) }
        if let energy { items.append(URLQueryItem(name: "energy", value: energy.rawValue)) }
        var request = readRequest(path: path)
        request.url = request.url?.appending(queryItems: items)
        return try await sendAPI(request, as: XPForecastRoutineDetailPayload.self)
    }

    /// `GET /forecast/exercise`: what an exercise by itself would add at `plannedAt`.
    func xpForecastExercise(_ exercise: PlannedExercisePayload, plannedAt: Date?, timeZone: String,
                            energy: RecoveryEnergyXPTier?) async throws -> XPForecastRoutineEstimatePayload {
        var items = [URLQueryItem(name: "timeZone", value: timeZone),
                     URLQueryItem(name: "activity", value: exercise.kind.activity.rawValue),
                     URLQueryItem(name: "indoor", value: exercise.kind.isIndoor ? "true" : "false")]
        switch exercise.target {
        case .metres(let metres): items.append(URLQueryItem(name: "metres", value: "\(metres)"))
        case .seconds(let seconds): items.append(URLQueryItem(name: "seconds", value: "\(seconds)"))
        case .none: break
        }
        if let plannedAt { items.append(URLQueryItem(name: "plannedAt", value: Self.forecastDate(plannedAt))) }
        if let energy { items.append(URLQueryItem(name: "energy", value: energy.rawValue)) }
        var request = readRequest(path: ["forecast", "exercise"])
        request.url = request.url?.appending(queryItems: items)
        return try await sendAPI(request, as: XPForecastRoutineEstimatePayload.self)
    }

    func xpForecastPlans() async throws -> XPForecastPlanListPayload {
        try await sendAPI(readRequest(path: ["forecast", "plans"]), as: XPForecastPlanListPayload.self)
    }

    func createXPForecastPlan(_ body: XPForecastPlanCreateRequest) async throws -> XPForecastPlanPayload {
        try await sendAPI(try writeRequest(path: ["forecast", "plans"], method: "POST", body: body),
                          as: XPForecastPlanPayload.self)
    }

    func updateXPForecastPlan(id: String, _ body: XPForecastPlanUpdateRequest) async throws -> XPForecastPlanPayload {
        try await sendAPI(try writeRequest(path: ["forecast", "plans", id], method: "PUT", body: body),
                          as: XPForecastPlanPayload.self)
    }

    func deleteXPForecastPlan(id: String) async throws {
        let request = try writeRequest(path: ["forecast", "plans", id], method: "DELETE", body: nil as XPForecastPlanCreateRequest?)
        let response: URLResponse
        do { (_, response) = try await transport(request) }
        catch { throw SkillsAPIError.transport }
        guard let http = response as? HTTPURLResponse else { throw SkillsAPIError.malformedResponse }
        switch http.statusCode {
        case 204, 404: return
        case 401, 403: throw SkillsAPIError.unauthorised
        default: throw SkillsAPIError.server(status: http.statusCode)
        }
    }

    private static func forecastDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    func readRequest(path: [String]) -> URLRequest {
        var request = URLRequest(url: path.reduce(baseURL) { $0.appendingPathComponent($1) })
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(readKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        return request
    }

    func writeRequest<Body: Encodable>(path: [String], method: String, body: Body?) throws -> URLRequest {
        guard let appWriteKey,
              !appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SkillsAPIError.writeNotConfigured }
        var request = URLRequest(url: path.reduce(baseURL) { $0.appendingPathComponent($1) })
        request.httpMethod = method
        request.setValue(appWriteKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try APIJSONCoding.encode(body)
        }
        return request
    }

    /// Like `send`, but decodes with `APIJSONCoding`: the fight routes encode
    /// dates as RFC 3339 strings, which a bare `JSONDecoder` rejects, and
    /// they answer 410 and 422, which `send` does not name.
    func sendAPI<Value: Decodable & Sendable>(
        _ request: URLRequest, as type: Value.Type, identifiesLampRefusal: Bool = false,
        identifiesWearRefusal: Bool = false, identifiesMixRefusal: Bool = false
    ) async throws -> Value {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch {
            throw SkillsAPIError.transport
        }
        guard let http = response as? HTTPURLResponse else {
            throw SkillsAPIError.malformedResponse
        }
        if identifiesLampRefusal, let refusal = try? JSONDecoder().decode(LampSpendErrorEnvelope.self, from: data) {
            switch (http.statusCode, refusal.error.code) {
            case (409, "lamps_not_held"): throw LampSpendRefusal.insufficientHeld
            case (409, "skill_at_maximum_level"): throw LampSpendRefusal.skillAtMaximumLevel
            case (400, "not_a_lamp"), (400, "lamp_request_invalid"): throw LampSpendRefusal.invalidRequest
            default: break
            }
        }
        if identifiesMixRefusal, [400, 409].contains(http.statusCode),
           let refusal = try? JSONDecoder().decode(WearErrorEnvelope.self, from: data) {
            throw ItemMixRefusal(code: refusal.error.code, message: refusal.error.message ?? "The items could not be mixed.")
        }
        if identifiesWearRefusal, [400, 404, 409].contains(http.statusCode),
           let refusal = try? JSONDecoder().decode(WearErrorEnvelope.self, from: data) {
            let serverWords = refusal.error.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw WearRefusal(code: refusal.error.code, message: serverWords.isEmpty
                ? Self.wearRefusalFallback(code: refusal.error.code) : serverWords)
        }
        var code: String? { (try? JSONDecoder().decode(DiaryAPIErrorEnvelope.self, from: data))?.error.code }
        switch http.statusCode {
        case 200..<300: break
        case 400: throw SkillsAPIError.invalidRequest
        case 401, 403: throw SkillsAPIError.unauthorised
        case 404 where code == "routine_not_found": throw XPForecastRoutineIsGone()
        case 409 where code == "too_many_plans": throw XPForecastPlanIsFull()
        case 409 where code == "energy_kept_elsewhere": throw EnergyKeptElsewhere()
        case 409: throw SkillsAPIError.conflict
        case 410: throw SkillsAPIError.fightRetired
        case 412: throw SkillsAPIError.stale
        case 422: throw SkillsAPIError.replayMismatch
        case 503 where code == "diaries_unavailable": throw SkillsAPIError.diariesDisabled
        default: throw SkillsAPIError.server(status: http.statusCode)
        }
        do {
            return try APIJSONCoding.decode(type, from: data)
        } catch {
            throw SkillsAPIError.malformedResponse
        }
    }

    private static func wearRefusalFallback(code: String) -> String {
        code == "wrong_slot" ? "That doesn't go in that slot." : "That item can't be worn."
    }

    /// Which device keeps the player's Energy, and the reading another carries
    /// on from. Nil from a server too old to say.
    func recoveryEnergyReading() async throws -> RecoveryEnergyReadingPayload? {
        do {
            let payload = try await sendAPI(readRequest(path: ["energy", "reading"]), as: RecoveryEnergyReadingPayload.self)
            do { return try payload.validated() } catch { throw SkillsAPIError.malformedResponse }
        } catch SkillsAPIError.server(status: 404) {
            return nil
        }
    }

    func putRecoveryEnergySnapshot(_ payload: RecoveryEnergySnapshotUploadPayload) async throws
        -> RecoveryEnergySnapshotReceiptPayload {
        guard let appWriteKey,
              !appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SkillsAPIError.writeNotConfigured }
        let payload = try payload.validated()
        var request = URLRequest(url: baseURL.appendingPathComponent("energy")
            .appendingPathComponent("snapshots").appendingPathComponent(payload.snapshotID))
        request.httpMethod = "PUT"
        request.setValue(appWriteKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        request.httpBody = try APIJSONCoding.encode(payload)
        let receipt = try await sendAPI(request, as: RecoveryEnergySnapshotReceiptPayload.self)
        guard receipt.snapshotID == payload.snapshotID,
              receipt.receivedAt.timeIntervalSince1970.isFinite else {
            throw SkillsAPIError.malformedResponse
        }
        return receipt
    }

    func recoveryEnergyWorkoutDebits(
        after sequence: Int64,
        limit: Int = 50
    ) async throws -> RecoveryEnergyWorkoutDebitPagePayload {
        try await get(
            baseURL
                .appendingPathComponent("energy")
                .appendingPathComponent("workout-debits")
                .appending(queryItems: [
                    URLQueryItem(name: "after", value: String(sequence)),
                    URLQueryItem(name: "limit", value: String(limit))
                ]),
            as: RecoveryEnergyWorkoutDebitPagePayload.self
        )
    }

    /// Rules v3: workouts the server re-priced, in revision order. Kept apart
    /// from the debit feed so its strict decoder never sees a changed cost.
    func recoveryEnergyWorkoutCostRevisions(
        after sequence: Int64,
        limit: Int = 50
    ) async throws -> RecoveryEnergyWorkoutCostRevisionPagePayload {
        try await get(
            baseURL
                .appendingPathComponent("energy")
                .appendingPathComponent("workout-cost-revisions")
                .appending(queryItems: [
                    URLQueryItem(name: "after", value: String(sequence)),
                    URLQueryItem(name: "limit", value: String(limit))
                ]),
            as: RecoveryEnergyWorkoutCostRevisionPagePayload.self
        ).validated(after: sequence)
    }

    func recoveryEnergyXPChallenges() async throws
        -> RecoveryEnergyXPChallengeListPayload {
        try await get(
            baseURL
                .appendingPathComponent("energy")
                .appendingPathComponent("xp-challenges"),
            as: RecoveryEnergyXPChallengeListPayload.self
        )
    }

    func applyRecoveryEnergyXP(
        _ queuedRequest: RecoveryEnergyXPOutboxRequest
    ) async throws -> RecoveryEnergyXPOutcomePayload {
        guard let appWriteKey,
              !appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SkillsAPIError.writeNotConfigured }
        let queuedRequest = try queuedRequest.validated()
        let attestation = queuedRequest.attestation
        let url = baseURL
            .appendingPathComponent("energy")
            .appendingPathComponent("workouts")
            .appendingPathComponent(attestation.workoutID)
            .appendingPathComponent("xp-finalisation")
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(appWriteKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        // Never re-encode a durable mutation. A prior response may have been
        // lost after server commit, so retries must use the byte-identical body.
        request.httpBody = queuedRequest.body
        let outcome = try await send(
            request,
            as: RecoveryEnergyXPOutcomePayload.self
        )
        return try outcome.validated()
    }

    /// `POST /awards/derived`: one on-device award, sent with the exact
    /// bytes the phone queued. A retry after a lost response is therefore
    /// the same request and answers `"duplicate": true`, never a second
    /// session; the route's `409` means the id already exists with a
    /// different body and surfaces here as `.conflict`.
    func submitDerivedAward(body: Data) async throws -> DerivedAwardReceiptPayload {
        guard let appWriteKey,
              !appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SkillsAPIError.writeNotConfigured }
        var request = URLRequest(
            url: baseURL.appendingPathComponent("awards").appendingPathComponent("derived")
        )
        request.httpMethod = "POST"
        request.setValue(appWriteKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        request.httpBody = body
        return try await sendAPI(request, as: DerivedAwardReceiptPayload.self)
    }

    /// `POST /activities/health` (stage 3): the D6 summary the phone scored
    /// locally, sent with the exact bytes queued. Byte-identical on retry,
    /// exactly as `submitDerivedAward` above; a 404 or 503 (the server is
    /// older, or `ACTIVITY_SCORING_ENABLED` is off) both fall to
    /// `.server(status:)`, which the store keeps queued rather than drops.
    /// `planID` is the plan it was started from, and `target` what was set for
    /// it, by which it is paid. Both go beside the bytes.
    /// `isRecordedHere` tells a run of Ironroad's own from one that was read in
    /// Apple Health, which a player can delete with the rest of Health's.
    func submitHealthActivity(body: Data, planID: String? = nil, target: WorkoutTarget = .none, isRecordedHere: Bool) async throws -> HealthActivityReceiptPayload {
        guard let appWriteKey,
              !appWriteKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw SkillsAPIError.writeNotConfigured }
        var request = URLRequest(
            url: baseURL.appendingPathComponent("activities").appendingPathComponent("health")
        )
        request.httpMethod = "POST"
        if let planID { request.setValue(planID, forHTTPHeaderField: HealthActivities.planHeader) }
        if let target = ActivityTrackSubmission.header(target) { request.setValue(target, forHTTPHeaderField: ActivityTrackSubmission.targetHeader) }
        request.setValue(appWriteKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(isRecordedHere ? "1" : "0", forHTTPHeaderField: HealthActivitySubmission.recordedHereHeader)
        request.timeoutInterval = 15
        request.httpBody = body
        return try await sendAPI(request, as: HealthActivityReceiptPayload.self)
    }

    /// `GET /events`: who is visiting now, and who has been.
    func randomEvents() async throws -> RandomEventsPayload {
        var request = readRequest(path: ["events"])
        request.setValue("1", forHTTPHeaderField: "X-Ironroad-Rook-Visits")
        return try await sendAPI(request, as: RandomEventsPayload.self)
    }

    /// `POST /events/{id}/complete`, with exactly the bytes kept for it, so that
    /// one sent again is the same request.
    func completeRandomEvent(id: Int64, body: Data) async throws -> RandomEventCompletionReceipt {
        var request = try writeRequest(path: ["events", String(id), "complete"], method: "POST", body: nil as Data?)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await sendAPI(request, as: RandomEventCompletionReceipt.self)
    }

    /// `POST /activities/questions/{recordID}/answer` (stage 4 Task 7):
    /// answers a pending "Same activity?" question. Same headers and timeout
    /// as `submitDerivedAward`/`submitHealthActivity`; idempotent on the
    /// server, so a retried tap after a lost response answers the same way.
    func answerActivityQuestion(recordID: String, answer: ActivityAnswer) async throws -> ActivityAnswerReceiptPayload {
        try await sendAPI(
            try writeRequest(
                path: ["activities", "questions", recordID, "answer"], method: "POST",
                body: ActivityAnswerRequest(answer: answer)
            ),
            as: ActivityAnswerReceiptPayload.self
        )
    }

    private func get<Value: Decodable & Sendable>(
        _ url: URL,
        as type: Value.Type
    ) async throws -> Value {
        var request = URLRequest(url: url)
        // Challenge/cursor reads are synchronization facts. A URL cache must
        // never replay an already-finalized challenge or an old high-water.
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(readKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        return try await send(request, as: type)
    }

    private func send<Value: Decodable & Sendable>(
        _ request: URLRequest,
        as type: Value.Type
    ) async throws -> Value {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch {
            // Transport errors can include request descriptions. Do not retain
            // arbitrary provider text beside credential-bearing requests.
            throw SkillsAPIError.transport
        }

        guard let http = response as? HTTPURLResponse else {
            throw SkillsAPIError.malformedResponse
        }

        switch http.statusCode {
        case 200..<300:
            break
        case 400:
            throw SkillsAPIError.invalidRequest
        case 401, 403:
            throw SkillsAPIError.unauthorised
        case 409:
            throw SkillsAPIError.conflict
        case 412:
            throw SkillsAPIError.stale
        default:
            throw SkillsAPIError.server(status: http.statusCode)
        }

        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw SkillsAPIError.malformedResponse
        }
    }
}

struct ItemMixRefusal: Error, Sendable { let code: String; let message: String }

extension SkillsAPIClient {
    func rivalRowReceipt(runID: UUID) async throws -> RivalRowReceipt {
        let request = readRequest(path: ["rival", "rowing", runID.uuidString.lowercased(), "receipt"])
        let receipt = try await sendAPI(request, as: RivalRowReceipt.self)
        guard receipt.runID == runID, receipt.settled || receipt.itemID == nil else { throw SkillsAPIError.malformedResponse }
        return receipt
    }

    func rivalForecast() async throws -> RivalProfile {
        try await sendAPI(readRequest(path: ["rival", "forecast"]), as: RivalProfile.self)
    }

    func rivalProfile() async throws -> RivalProfile {
        try await sendAPI(readRequest(path: ["rival"]), as: RivalProfile.self)
    }

    func saveRival(_ settings: RivalSettings) async throws -> RivalProfile {
        try await sendAPI(writeRequest(path: ["rival"], method: "PUT", body: settings), as: RivalProfile.self)
    }

    func meetRival(_ request: RivalMeetingRequest, activity: ActivityType? = nil) async throws -> RivalProfile {
        var call = try writeRequest(path: ["rival", "meet"], method: "POST", body: request)
        if let activity { call.setValue(activity.rawValue, forHTTPHeaderField: "X-Ironroad-Rival-Activity") }
        return try await sendAPI(call, as: RivalProfile.self)
    }

    func wagerRival(_ request: RivalWagerRequest) async throws -> RivalProfile {
        try await sendAPI(writeRequest(path: ["rival", "wager"], method: "POST", body: request), as: RivalProfile.self)
    }
}
