import IronroadCore
import Observation
import SwiftUI

/// Which skill is open, and what is open beside it.
///
/// The iPhone pushes these pages over one another and an iPad stands them side
/// by side, so both keep the one list, and the reads under way with it. A
/// window that is made narrower or wider then shows the same place.
@MainActor @Observable
final class SkillsPlace {
    private var path: [SkillsRoute] = []
    /// The time the tab was opened, on iPhone, that `path` belongs to. Opening
    /// the tab again there starts at the grid, so an older list is not read.
    private var presentation: UUID?
    /// What an iPad shows when nothing has been opened.
    private(set) var lastViewed: Skill?
    /// The week picked on the training chart, or nil for this one.
    var week: Date?
    /// Whether the XP ADJUSTMENTS fold is open.
    var showsAdjustments = false
    /// Everybody's total levels, which lie over the page.
    let friends = FriendsPlace()

    @ObservationIgnored private var ledgers: [Skill: PhoneSkillLedgerViewModel] = [:]
    @ObservationIgnored private var lifts: [Skill: PhoneSkillLiftsViewModel] = [:]
    @ObservationIgnored private var liftHistories: [SkillsRoute: PadLiftHistory] = [:]
    @ObservationIgnored private var sets: [SkillsRoute: PhoneSkillSetLedgerViewModel] = [:]
    @ObservationIgnored private var workouts: [SkillsRoute: PhoneWorkoutDetailViewModel] = [:]
    /// The player's progress as it stood when the iPad last read each history.
    @ObservationIgnored var revisionRead: [Skill: Int] = [:]

    func clear() {
        path = []
        presentation = nil
        lastViewed = nil
        week = nil
        showsAdjustments = false
        friends.clear()
        ledgers = [:]
        lifts = [:]
        liftHistories = [:]
        sets = [:]
        workouts = [:]
        revisionRead = [:]
    }

    // MARK: - The iPhone's stack

    func phonePath(in opening: UUID) -> Binding<[SkillsRoute]> {
        Binding(get: { self.path(in: opening) }, set: { new in
            let old = self.path(in: opening)
            if old.isEmpty, let skill = new.first?.skill { self.forget(skill) }
            if !SkillsOpen.holdsHistory(new) { self.showsAdjustments = false }
            self.store(new, in: opening)
        })
    }

    /// A skill opened from the iPhone's grid is read afresh, as it always was.
    private func forget(_ skill: Skill) {
        ledgers[skill] = nil
        lifts[skill] = nil
        liftHistories = liftHistories.filter { $0.key.skill != skill }
        sets = sets.filter { $0.key.skill != skill }
        week = nil
        showsAdjustments = false
    }

    // MARK: - The iPad's columns

    func open(in opening: UUID) -> SkillsOpen {
        SkillsOpen(path: path(in: opening), lastViewed: lastViewed)
    }

    /// Whether the player opened the record, or it stands there by itself.
    func hasOpenedRecord(in opening: UUID) -> Bool { path(in: opening).count > 1 }

    /// Choosing the skill already in view changes nothing, so a second tap
    /// never closes the lift beside it.
    func choose(_ skill: Skill, in opening: UUID) {
        guard skill != open(in: opening).skill else { return }
        week = nil
        showsAdjustments = false
        store([.skill(skill)], in: opening)
    }

    func show(_ record: SkillsOpen.Record, in opening: UUID) {
        let open = open(in: opening)
        guard record.key != open.record.key || !open.pushed.isEmpty || !hasOpenedRecord(in: opening) else { return }
        if record.key != open.record.key { showsAdjustments = false }
        store(SkillsOpen.path(open.skill, record), in: opening)
    }

    /// The pages lying over the record, in the record's own column.
    func pushed(in opening: UUID) -> Binding<[SkillsRoute]> {
        Binding(get: { self.open(in: opening).pushed }, set: { new in
            let open = self.open(in: opening)
            guard new != open.pushed else { return }
            self.store(SkillsOpen.path(open.skill, open.record, pushed: new), in: opening)
        })
    }

    /// The mindful award unfolded under its row.
    func award(in opening: UUID) -> Binding<SkillsRoute?> {
        Binding(get: { self.open(in: opening).award }, set: { new in
            let open = self.open(in: opening)
            self.store(SkillsOpen.path(open.skill, open.record, pushed: new.map { [$0] } ?? []), in: opening)
        })
    }

    /// Everything lying over the skill, where the page has room for one column
    /// beside the grid.
    func overSkill(in opening: UUID) -> Binding<[SkillsRoute]> {
        Binding(get: { self.path(in: opening).dropFirst().filter { !$0.isAward } }, set: { new in
            guard new != self.path(in: opening).dropFirst().filter({ !$0.isAward }) else { return }
            self.store([.skill(self.open(in: opening).skill)] + new, in: opening)
        })
    }

    private func path(in opening: UUID) -> [SkillsRoute] {
        presentation == nil || presentation == opening ? path : []
    }

    private func store(_ new: [SkillsRoute], in opening: UUID) {
        // The pages inside a workout share its read, which lasts while it is open.
        workouts = workouts.filter { new.contains($0.key) }
        path = new
        presentation = opening
        if let skill = new.first?.skill { lastViewed = skill }
    }

    // MARK: - What the pages read

    func ledger(for skill: Skill, settings: ConnectionSettings) -> PhoneSkillLedgerViewModel {
        if let kept = ledgers[skill] { return kept }
        #if DEBUG
        let model = PhoneSkillLedgerViewModel(skill: skill, settings: settings, request: samples?.ledger,
                                              pageRequest: samples?.olderLedger)
        #else
        let model = PhoneSkillLedgerViewModel(skill: skill, settings: settings)
        #endif
        ledgers[skill] = model
        return model
    }

    func liftList(for skill: Skill, settings: ConnectionSettings) -> PhoneSkillLiftsViewModel {
        if let kept = lifts[skill] { return kept }
        #if DEBUG
        let model = PhoneSkillLiftsViewModel(skill: skill, settings: settings, request: samples?.lifts)
        #else
        let model = PhoneSkillLiftsViewModel(skill: skill, settings: settings)
        #endif
        lifts[skill] = model
        return model
    }

    /// The lift as last read, since the one opened may have been read before a workout.
    func latest(_ lift: LiftRecordPayload, of skill: Skill, settings: ConnectionSettings) -> LiftRecordPayload {
        liftList(for: skill, settings: settings).payload?.lifts.first { $0.key == lift.key } ?? lift
    }

    func liftHistory(of lift: LiftRecordPayload, skill: Skill, settings: ConnectionSettings) -> PadLiftHistory {
        let route = SkillsRoute.lift(skill, lift)
        if let kept = liftHistories[route] { return kept }
        let live: PadLiftHistory.Read = {
            try await PhoneLiftRecordScreen.readHistory(of: lift, skill: skill, settings: settings)
        }
        #if DEBUG
        let model = PadLiftHistory(read: samples?.history(of: lift, skill: skill) ?? live)
        #else
        let model = PadLiftHistory(read: live)
        #endif
        liftHistories[route] = model
        return model
    }

    func setLedger(_ entry: SkillLedgerEntryPayload, skill: Skill, version: Int,
                   settings: ConnectionSettings) -> PhoneSkillSetLedgerViewModel {
        let route = SkillsRoute.sets(skill, entry, version: version)
        // The route is the workout's, so a row read again after a change needs a page of its own.
        if let kept = sets[route], kept.entry == entry { return kept }
        #if DEBUG
        let preloaded = samples?.workout(for: entry, skill: skill)
        #else
        let preloaded: WorkoutDetailPayload? = nil
        #endif
        let model = PhoneSkillSetLedgerViewModel(entry: entry, skill: skill, settings: settings,
                                                 sourceConfigurationVersion: version, preloadedWorkout: preloaded)
        sets[route] = model
        return model
    }

    /// The workout a row opened, for its own page and the ones inside it.
    func workout(_ destination: SkillLedgerWorkoutDestination, _ entry: SkillLedgerEntryPayload, skill: Skill,
                 settings: ConnectionSettings) -> PhoneWorkoutDetailViewModel {
        let route = SkillsRoute.workout(skill, entry)
        if let kept = workouts[route] { return kept }
        #if DEBUG
        let sample = samples?.workout(around: entry)
        let request = sample.map { sample in { @Sendable (_: URL, _: String, _: String) in sample } } ?? destination.detail
        #else
        let request = destination.detail
        #endif
        let model = PhoneWorkoutDetailViewModel(workoutID: destination.workoutID, settings: settings, request: request)
        workouts[route] = model
        return model
    }

    #if DEBUG
    @ObservationIgnored private(set) var samples: SkillsSamples?
    /// Opened with the page, since the card is drawn by the shell.
    @ObservationIgnored private(set) var opensPowerCard = false
    /// Another iPad's page, drawn inside this one's.
    @ObservationIgnored private(set) var proofSize: CGSize?

    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open: a skill, then
    /// `history`, `lift`, `sets`, `workout` or `mindful`; `power` for the Power
    /// level card; `loading`, `failed` or `empty` for what the reads answer;
    /// `live` to read the server; `page-971x573` for another iPad's page;
    /// `friends` for everybody's total levels (`FriendsSamples`).
    func open(_ words: [String]) {
        samples = words.contains("live") ? nil
            : SkillsSamples(answer: words.compactMap(SkillsSamples.Answer.init).first ?? .filled)
        var skill: Skill?
        for word in words {
            if let named = Skill(rawValue: word) {
                skill = named
                path = [.skill(named)]
            } else if word == "power" {
                opensPowerCard = true
            } else if word.hasPrefix("page-") {
                let sides = word.dropFirst(5).split(separator: "x").compactMap { Double($0) }
                if sides.count == 2 { proofSize = CGSize(width: sides[0], height: sides[1]) }
            } else if let record = SkillsSamples.record(word, for: skill ?? .chest) {
                path = record
            }
        }
        lastViewed = path.first?.skill
        FriendsSamples.asked?.open(friends)
    }
    #endif
}
