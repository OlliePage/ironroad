#if DEBUG
import IronroadCore
import SwiftUI

/// The result, the forge and the drop with fictional numbers and no server, for
/// a picture or a hand-held look at any of their states:
///
///     --ironroad-open=result/3/loot            three raised levels and a sealed box
///     --ironroad-open=result/3/loot/tap        the same, tapped after a second
///     --ironroad-open=result/0/everyday/tap    no raised level, everyday items
///     --ironroad-open=result/9/clue/bonus/next
///     --ironroad-open=result/3/loot/pet        and a won pet, or two of them with `pets`
///     --ironroad-open=result/3/loot/saved      skills whose rust breaks off (`timed` plays it)
///     --ironroad-open=result/correction|fading|offline|gone
///     --ironroad-open=forge/9/6.95             nine skills, held at one moment
///     --ironroad-open=chest/clue/tap/727x905   the drop in a page's pane
///
/// `age=900` holds a tapped chest that many milliseconds into its opening.
/// Any of them takes a size, such as `744x1133`, drawn to scale, and
/// `narrow=1.5` and `wide=3`, the seconds at which its window crosses to the
/// iPhone's width and back.
struct PadResultProof: View {
    nonisolated static let words: [String] = {
        if TrainFixture.board == .petResult { return ["result", "nodrop"] }
        let prefix = "--ironroad-open="
        let words = ProcessInfo.processInfo.arguments.first { $0.hasPrefix(prefix) }
            .map { $0.dropFirst(prefix.count).split(separator: "/").map(String.init) } ?? []
        return ["result", "forge", "chest"].contains(words.first) ? words : []
    }()
    nonisolated static var isRequested: Bool { !words.isEmpty }

    nonisolated static func number(_ name: String) -> Double? {
        words.first { $0.hasPrefix(name + "=") }.flatMap { Double($0.dropFirst(name.count + 1)) }
    }

    /// When the chest is tapped, for a picture nobody is there to tap in.
    nonisolated static var tapsAfter: Double? { words.contains("tap") ? 1 : number("tap") }

    private static var size: CGSize? {
        words.lazy.compactMap { word -> CGSize? in
            let sides = word.split(separator: "x").compactMap { Double($0) }
            return sides.count == 2 ? CGSize(width: sides[0], height: sides[1]) : nil
        }.first
    }

    @StateObject private var fixture = PadResultFixture()
    @State private var isNarrow = false
    @State private var detail: PhoneSealedRewardDetail?

    var body: some View {
        ZStack {
            PadGateBackdrop(isDimmed: true).ignoresSafeArea()
            if Self.words.first == "chest" {
                chest
            } else if TrainFixture.board == .petResult {
                // As the app shows it: over the whole screen.
                moment
            } else {
                framed { moment }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { if Self.words.first == "chest" { detail = fixture.drop } }
        .task { await cross() }
        .task { await fixture.inbox.refresh() }
    }

    private func cross() async {
        guard let narrow = Self.number("narrow") else { return }
        try? await Task.sleep(for: .seconds(narrow))
        isNarrow = true
        guard let wide = Self.number("wide") else { return }
        try? await Task.sleep(for: .seconds(max(0, wide - narrow)))
        isNarrow = false
    }

    private func framed(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        GeometryReader { proxy in
            let whole = Self.size ?? CGSize(width: proxy.size.width, height: proxy.size.height)
            let size = isNarrow ? CGSize(width: 600, height: whole.height) : whole
            let scale = min(1, proxy.size.width / whole.width, proxy.size.height / whole.height)
            content()
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    @ViewBuilder
    private var moment: some View {
        if Self.words.first == "forge", let time = Self.words.dropFirst(2).lazy.compactMap({ Double($0) }).first,
           let receipt = fixture.outcome.kinetics {
            ZStack {
                PadGateBackdrop(isDimmed: true).ignoresSafeArea()
                PhoneKineticsForgeView(awards: fixture.outcome.skillAwards, totalXP: fixture.outcome.totalXP,
                                       receipt: receipt, onContinue: {}, previewTime: time, isWide: true)
            }
        } else {
            PhoneWorkoutOutcomeScreen(
                detail: fixture.detail, inbox: fixture.inbox, performStoredAction: { _ in }, openAdventureLog: {},
                openSealedReward: { try await fixture.open($0) },
                readSaved: Self.words.contains("saved") ? { _ in fixture.saved } : nil, itemLog: fixture.itemLog,
                revealImmediately: !Self.words.contains("timed"), settings: fixture.settings)
        }
    }

    private var chest: some View {
        let size = Self.size ?? CGSize(width: 821, height: 905)
        return Color.clear
            .sealedRewardDetail($detail, identifier: "pad.proof.chest", settings: fixture.settings, itemLog: fixture.itemLog)
            .environment(\.shellLayout, .make(size: CGSize(width: 1_362, height: 980), inFight: false))
            .frame(width: size.width, height: size.height)
    }
}

@MainActor
private final class PadResultFixture: ObservableObject {
    let settings: ConnectionSettings
    let inbox: PhoneOutcomeInbox
    let itemLog: PhoneItemLogStore
    let detail: PhoneOutcomeDetail
    let outcome: WorkoutOutcomePayload
    private let words = PadResultProof.words
    private var attempts = 0

    /// Where each skill stood after the workout and what it earned, for as many
    /// as a full day of training touches. The first three are the drawings'.
    private static let samples: [(Skill, Double, Double)] = [
        (.back, 395_874, 78_240), (.biceps, 194_031, 36_115), (.forearms, 119_325, 21_246),
        (.chest, 236_100, 40_310), (.shoulders, 171_260, 33_905), (.triceps, 91_480, 18_770),
        (.quads, 104_730, 20_415), (.hamstrings, 63_920, 11_960), (.glutes, 47_300, 9_884)
    ]

    init() {
        let words = PadResultProof.words
        let settings = ConnectionSettings(defaults: UserDefaults(suiteName: "Ironroad.PadResultProof." + UUID().uuidString)!,
            activatesConnectivity: false, loadsStoredValues: false, bundledCredentials: { _ in nil },
            phoneProfileWriter: { _ in 0 })
        _ = settings.save(serverURLString: "https://pad-result-proof.invalid", readKey: "fictional-read",
                          appWriteKey: "fictional-write", notificationWriteKey: "",
                          accountTag: nil, appleUserID: nil)
        self.settings = settings
        itemLog = PhoneItemLogStore(settings: settings, fetchItemLog: { _, _ in throw URLError(.notConnectedToInternet) })
        let raised = words.lazy.compactMap { Int($0) }.first ?? 3
        outcome = TrainFixture.board == .petResult ? TrainLogBoards.pushAResult(hasChest: false, pets: [.chest], levels: 2)
            : Self.outcome(id: 1, raised: raised, words: words, isForge: words.first == "forge")
        // `next` leaves a second result unseen, which is what offers Next. A
        // forge plays only for a result that reached this device unseen.
        var unseen = words.contains("next") ? [Self.outcome(id: 2, raised: 0, words: words, isForge: false)] : []
        if words.first == "forge" { unseen.append(outcome) }
        let client = Self.client(unseen: unseen)
        inbox = PhoneOutcomeInbox(clientProvider: { client })
        let envelope = CachedNotificationEnvelope(eventID: outcome.id, title: "Loot found",
            body: "135,601 XP earned from Pull A. A loot box is waiting.", receivedAt: Date())
        if words.contains("offline") {
            detail = .connectionRequired(eventID: outcome.id, envelope: envelope)
        } else if words.contains("gone") {
            detail = .unavailable(eventID: outcome.id, envelope: nil)
        } else if words.contains("correction") {
            let rows = Self.rows(2)
            detail = .correction(CorrectionOutcomePayload(id: outcome.id, cause: .hevyEdit, sourceWorkoutID: "proof",
                occurredAt: outcome.occurredAt, finalizedAt: outcome.occurredAt, skills: rows,
                presentation: try! CorrectionContentV1.make(cause: .hevyEdit, skills: rows), seenAt: outcome.occurredAt))
        } else if words.contains("fading") {
            let rows = Self.rows(3).map { Self.row($0.skill, before: $0.totalXPAfter, after: $0.totalXPBefore) }
            let forecast = outcome.occurredAt.addingTimeInterval(DecayDigestConstants.warningSeconds)
            detail = .decayDigest(DecayDigestOutcomePayload(id: outcome.id, occurredAt: outcome.occurredAt,
                finalizedAt: outcome.occurredAt, forecastAt: forecast, skills: rows,
                presentation: try! DecayDigestContentV1.make(skills: rows, forecastAt: forecast), seenAt: outcome.occurredAt))
        } else {
            detail = .canonical(outcome)
        }
    }

    private static func client(unseen: [WorkoutOutcomePayload]) -> WorkoutOutcomeClient {
        struct Page: Encodable {
            let schemaVersion = 1
            let outcomes: [WorkoutOutcomePayload]
            let unseenCount: Int
            let hasMore = false
        }
        return WorkoutOutcomeClient(baseURL: URL(string: "https://pad-result-proof.invalid")!, readKey: "fictional-read",
            notificationWriteKey: "fictional-receipt", transport: .init(send: { request in
                guard request.httpMethod == "GET", request.url?.path == "/outcomes" else { throw URLError(.notConnectedToInternet) }
                return (try APIJSONCoding.encode(Page(outcomes: unseen, unseenCount: unseen.count)),
                        HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }))
    }

    var drop: PhoneSealedRewardDetail? {
        SealedRewardReveal(reward: outcome.reward).map {
            PhoneSealedRewardDetail(title: words.contains("clue") ? "Back" : outcome.workoutTitle,
                                    chest: SealedRewardOpening($0), request: { try await self.open($0) }, opened: {})
        }
    }

    private static func level(_ xp: Double) -> Int { LevelCurve.level(forXP: Int(xp.rounded(.down))) }

    private static func row(_ skill: Skill, before: Double, after: Double) -> WorkoutOutcomeSkillProgression {
        .init(skill: skill, totalXPBefore: before, totalXPAfter: after, levelBefore: level(before), levelAfter: level(after))
    }

    private static func rows(_ count: Int) -> [WorkoutOutcomeSkillProgression] {
        samples.prefix(count).map { skill, after, earned in row(skill, before: after - earned, after: after) }
            .sorted(as: Skill.allCases)
    }

    /// Every one of these is a result the server could have sent: it is checked
    /// as an arriving one is.
    private static func outcome(id: Int, raised: Int, words: [String], isForge: Bool) -> WorkoutOutcomePayload {
        let changed = raised == 0 ? [row(.endurance, before: 80_945, after: 81_981)] : rows(raised)
        let title = raised == 0 ? "Walking" : "Pull A"
        let awards = changed.map { row in
            WorkoutOutcomeSkillAward(skill: row.skill, xpAwarded: row.totalXPAfter - row.totalXPBefore,
                totalXPBefore: row.totalXPBefore, totalXPAfter: row.totalXPAfter,
                levelBefore: row.levelBefore, levelAfter: row.levelAfter)
        }
        let skills = Skill.allCases.map { skill in
            changed.first { $0.skill == skill } ?? row(skill, before: 52_000, after: 52_000)
        }
        let total = awards.reduce(0) { $0 + $1.xpAwarded }
        let reward: WorkoutOutcomeReward? = words.contains("nodrop") || isForge ? nil
            : .sealed(dropID: "pad-proof", clueCasket: words.contains("clue"))
        let presentation = try! WorkoutOutcomePresenter.make(
            facts: WorkoutOutcomePresentationFacts(workoutTitle: title, totalXP: total, skillAwards: awards, reward: reward),
            preferences: .defaults, content: EnglishWorkoutOutcomeContentV1()).presentation
        let date = Date(timeIntervalSince1970: 1_791_306_000)
        return try! WorkoutOutcomePayload(schemaVersion: 2, id: "evt_" + String(format: "%032llx", Int64(id)), source: .hevy,
            sourceWorkoutID: "pad-proof", workoutID: "pad-proof", workoutTitle: title, occurredAt: date, finalizedAt: date,
            energyXP: .init(status: .neutralUnavailable, tier: nil, multiplierNumerator: 1, multiplierDenominator: 1),
            totalXP: total, totalLevelBefore: skills.reduce(0) { $0 + $1.levelBefore },
            totalLevelAfter: skills.reduce(0) { $0 + $1.levelAfter },
            skillAwards: awards, reward: reward, presentation: presentation, seenAt: isForge || id == 2 ? nil : date,
            progression: .init(asOf: date, skills: skills),
            kinetics: Kinetics.forge(xp: words.contains("spark") ? 600 : total, bankedUnits: 10_053_879_000),
            bonusWeekend: words.contains("bonus") ? BonusWeekend(startsAt: date.addingTimeInterval(-86_400)) : nil,
            petWins: words.contains("pets") ? [.chest, .conditioning] : words.contains("pet") ? [.chest] : []).validated()
    }

    /// As many as the result raised, the first of them back to its best.
    var saved: WorkoutSavedPayload {
        let skills = outcome.skillAwards.map(\.skill)
        return WorkoutSavedPayload(
            saved: outcome.skillAwards.enumerated().map { index, award in
                .init(skill: award.skill, levelBefore: award.levelBefore, levelAfter: award.levelAfter, bestLevel: award.levelAfter + (index == 0 ? 0 : 2))
            },
            stillFading: Skill.allCases.filter { !skills.contains($0) }.enumerated().map { .init(skill: $1, levelsLost: [0, 1, 5][$0 % 3]) },
            next: .init(id: "routine:legs", title: "Legs", skills: [.quads, .hamstrings, .glutes, .calves, .core], lastDoneAt: nil))
    }

    func open(_ workoutID: String) async throws -> OpenDropsResponse {
        attempts += 1
        try await Task.sleep(for: .seconds(0.4))
        if words.contains("fail"), attempts == 1 { throw URLError(.networkConnectionLost) }
        let items: [SessionDropItemPayload]
        if words.contains("everyday") {
            items = [.init(itemID: "fragment_iron_frame", quantity: 2), .init(itemID: "lamp_lesser", quantity: 1)]
        } else if words.contains("clue") {
            items = [.init(itemID: "lamp_standard", quantity: 1)]
        } else {
            let all: [SessionDropItemPayload] = [
                .init(itemID: "plate_gauntlets", quantity: 1), .init(itemID: "fragment_iron_frame", quantity: 2),
                .init(itemID: "fragment_ash_icons", quantity: 1), .init(itemID: "lamp_greater", quantity: 1),
                .init(itemID: "stack_pin_dirk", quantity: 1), .init(itemID: "lamp_lesser", quantity: 3),
                .init(itemID: "fragment_moor_palette", quantity: 1)]
            items = Array(all.prefix(Int(PadResultProof.number("items") ?? 5)))
        }
        return .init(workoutID: workoutID, items: items, opened: true, duplicate: false,
                     newItemIDs: items.map(\.itemID).filter { ["plate_gauntlets", "fragment_ash_icons"].contains($0) })
    }
}

private extension Array where Element == WorkoutOutcomeSkillProgression {
    func sorted(as order: [Skill]) -> Self {
        sorted { order.firstIndex(of: $0.skill)! < order.firstIndex(of: $1.skill)! }
    }
}
#endif
