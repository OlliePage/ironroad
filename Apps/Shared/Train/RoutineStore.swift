import Foundation
import IronroadCore
import Observation

/// The routine open on its page, and every routine changed here whose change
/// the server has not taken. A change is on disk before it is on screen, and
/// goes to the server by itself: there is no Save button to forget.
@MainActor @Observable
final class RoutineStore {
    /// The routine on the page. Its document is as the page shows it, with the
    /// weights START would offer.
    struct Page {
        fileprivate(set) var document: RoutineDocument
        /// What START begins, with nothing read and nothing sent first.
        fileprivate(set) var start: TrainStartPayload
        fileprivate(set) var plan: RoutinePlan
        /// Changed since it was opened, so nothing read may take its place.
        fileprivate var isChanged = false
        /// Just added, so what they pay is not known until the server has said.
        fileprivate(set) var unpriced: Set<String> = []

        /// Still Hevy's, with nothing changed here.
        var isHevys: Bool { !document.isOwn && !StarterRoutines.isStarter(document.id) }
        /// Came from Hevy, whatever has been changed since. It keeps the badge.
        var isFromHevy: Bool { isHevys || document.isFromHevy }
        /// Nil for one with nothing in it, or while a distance has no time.
        var minutes: Int? { RoutineEdits.minutes(document.exercises, recentSeconds: start.recentSeconds ?? []) }

        func figures(_ exercise: RoutineDocument.Exercise) -> TrainExerciseFigures? {
            start.figures.exercises.first { $0.templateID == exercise.templateID }
        }
    }

    struct Notice: Equatable {
        let id = UUID()
        let kind: RoutineNotice
        var canUndo: Bool { RoutineStore.canUndo(kind) }
        /// Seconds it stays.
        var time: Double { canUndo ? 6 : 4.2 }
    }

    private struct StripKey: Equatable {
        let exercise: UUID, set: UUID, start: TrainStartPayload
    }

    private enum Removed {
        case exercises([RoutineDocument.Exercise], of: String)
        case routine(RoutineDocument)
    }

    private nonisolated static func canUndo(_ kind: RoutineNotice) -> Bool { [.exerciseRemoved, .routineDeleted, .hevysNow].contains(kind) }

    private(set) var page: Page?
    private(set) var notice: Notice?
    /// The routine whose newer version in Hevy has been answered since the list was last read.
    private(set) var answeredID: String?

    /// A page that draws routines is out of date: after a change, and again
    /// with `isSaved` once the server has it.
    @ObservationIgnored var changed: (_ isSaved: Bool) -> Void = { _ in }

    @ObservationIgnored private let services: LiveWorkoutStore.Services
    @ObservationIgnored private var scope: String
    @ObservationIgnored private var saves: [String: RoutineSaves] = [:]
    /// The routine the page was opened by, which may be Hevy's while its own version is on it.
    @ObservationIgnored private var asked: String?
    /// Deleted since the list was last read.
    @ObservationIgnored private var deleted: Set<String> = []
    @ObservationIgnored private var removed: Removed?
    /// Of the exercises added here, for a name made from them.
    @ObservationIgnored private var mainSkills: [String: Skill] = [:]
    @ObservationIgnored private var strip: (key: StripKey, xp: [SetXP])?
    @ObservationIgnored private var timers: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var sending: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var fading: Task<Void, Never>?
    /// The player is told once that a change waits, and not at each try.
    @ObservationIgnored private var hasSaidUnsaved = false

    init(_ services: LiveWorkoutStore.Services) {
        self.services = services
        scope = services.scope()
        load()
    }

    private func load() {
        guard services.isReady, services.canLog else { return }
        saves = services.files.routines(scope: scope).filter { $0.value.hasUnsent }
    }

    /// The other player's changes stay on disk under their own name.
    func accountChanged(to scope: String) {
        timers.values.forEach { $0.cancel() }
        (timers, sending, saves, deleted, removed) = ([:], [:], [:], [], nil)
        page = nil
        asked = nil
        answeredID = nil
        notice = nil
        hasSaidUnsaved = false
        self.scope = scope
        load()
    }

    // MARK: - What the rest of the app reads

    private var unsent: [RoutineDocument] { saves.values.filter(\.hasUnsent).compactMap(\.document) }

    /// `payload` with what was changed here and is not on the server yet. The
    /// routine may still go by the name Hevy's had. A plan and a past workout
    /// stay as they were read: they are not the routine they count as.
    func applied(to payload: TrainStartPayload) -> TrainStartPayload {
        guard payload.planID == nil, payload.document?.id != "" else { return payload }
        return unsent.first { $0.id == payload.routineID || $0.sourceRoutineID == payload.routineID }.map(payload.carrying) ?? payload
    }

    /// The list with the same changes, so that it never says what the page did not.
    func applied(to home: TrainHomePayload) -> TrainHomePayload {
        let unsent = unsent
        guard !unsent.isEmpty || !deleted.isEmpty else { return home }
        func card(_ card: TrainRoutineCard) -> TrainRoutineCard? {
            if deleted.contains(card.routineID) { return nil }
            guard let own = unsent.first(where: { $0.id == card.routineID || $0.sourceRoutineID == card.routineID }) else { return card }
            return TrainRoutineCard(
                routineID: own.id, title: own.title, folderTitle: card.folderTitle, source: "ironroad", exerciseCount: own.exercises.count,
                setCount: own.workingSetCount, minutes: RoutineEdits.minutes(own.exercises, recentSeconds: card.minutes.map { [Double($0) * 60] } ?? []),
                lastXP: card.lastXP, lastDoneAt: card.lastDoneAt, skills: card.skills, templateIDs: own.exercises.map(\.templateID),
                inReach: card.inReach,
                recordInReach: card.recordInReach.flatMap { record in own.exercises.contains { $0.templateID == record.templateID } ? record : nil },
                isFromHevy: card.isFromHevy ?? (card.source == "hevy"), isNewerInHevy: card.isNewerInHevy, folderID: card.folderID)
        }
        let planned = home.planned?.map { plan -> TrainPlannedToday in
            guard let id = plan.routineID else { return plan }
            if deleted.contains(id) { return plan.standing(under: nil) }
            guard let own = unsent.first(where: { $0.id == id || $0.sourceRoutineID == id }) else { return plan }
            return plan.standing(under: own.id, title: own.title)
        }
        return TrainHomePayload(schemaVersion: home.schemaVersion, parts: home.parts, suggested: home.suggested.flatMap(card),
                                routines: home.routines.compactMap(card), problem: home.problem, fetchedAt: home.fetchedAt, folders: home.folders,
                                planned: planned)
    }

    /// The list has been read again, so it no longer has what was deleted.
    func listWasRead() {
        deleted = []
        answeredID = nil
    }

    /// Hevy's newer version, as a page that only shows it.
    func page(of version: HevyVersionPayload) -> Page { make(version.start.routine, version.start, unpriced: []) }

    /// What START would begin, to be read and not changed.
    func page(of start: TrainStartPayload) -> Page { make(start.asBegun, start, unpriced: []) }

    // MARK: - The page

    /// The page has been asked for and shows what is read of `id` from now on.
    func open(_ id: String) {
        asked = id
        page = nil
    }

    /// Shows `start`, or a newer reading of what is on the page already.
    func show(_ start: TrainStartPayload, for id: String) {
        guard asked == id else { return }
        let document = start.routine
        if let page, isOnPage(start.routineID, page) {
            guard !page.isChanged, saves[page.document.id] == nil else { return }
            // The same routine keeps its IDs, or an open card would shut.
            let isSame = page.document.id == document.id && page.document.title == document.title && page.start.exercises == start.exercises
            if isSame {
                self.page = make(page.document, start)
                return
            }
        }
        hasSaidUnsaved = false
        page = make(document, start, unpriced: [])
    }

    /// A routine with nothing in it. It is kept, and sent, once it has an
    /// exercise. `player` prices what joins it.
    func startNew(_ player: TrainPlayerFigures) {
        let document = RoutineDocument(id: RoutineDocument.newID(), title: RoutineEdits.name(mainSkills: []), titleIsTyped: false,
                                       createdAt: services.now(), exercises: [])
        asked = document.id
        hasSaidUnsaved = false
        page = make(document, TrainStartPayload(schemaVersion: 1, routineID: document.id, title: document.title, exercises: [],
                                                figures: .init(player: player, exercises: []), lastXP: nil), isChanged: true, unpriced: [])
    }

    private func isOnPage(_ id: String, _ page: Page) -> Bool { page.document.id == id || page.document.sourceRoutineID == id }

    private func make(_ document: RoutineDocument, _ start: TrainStartPayload, isChanged: Bool = false, unpriced: Set<String>? = nil) -> Page {
        let start = start.carrying(document), unpriced = unpriced ?? page?.unpriced ?? []
        return Page(document: start.routine, start: start, plan: RoutinePlan(start, document: document, unpriced: unpriced, at: services.now()),
                    isChanged: isChanged, unpriced: unpriced)
    }

    /// What the open set would pay with each count. Kept, because the page is
    /// drawn again at every touch and this takes longer than all the rest of it.
    func strip(set: UUID, of exercise: UUID) -> [SetXP] {
        guard let page else { return [] }
        let asked = StripKey(exercise: exercise, set: set, start: page.start)
        if let strip, strip.key == asked { return strip.xp }
        let xp = page.plan.strip(set: set, of: exercise)
        strip = (asked, xp)
        return xp
    }

    /// The page is left, or the app is: what has not gone goes now.
    func sendNow() { for id in Array(saves.keys) { Task { await send(id) } } }

    func close() {
        sendNow()
        asked = nil
        page = nil
        saves = saves.filter { $0.value.hasUnsent }
        if notice?.kind == .exerciseRemoved { clearNotice() }
    }

    // MARK: - Changing it

    /// The first change to one of Hevy's, or to a ready-made one, makes the
    /// player's own. Hevy's stays as it was.
    func edit(_ change: (inout RoutineDocument) -> Void) {
        guard let page else { return }
        let before = page.document
        var document = before
        change(&document)
        guard document != before else { return }
        if !document.isOwn {
            if page.isHevys { say(.ownVersion) }
            document = document.ownVersion(at: services.now())
        }
        if !document.titleIsTyped {
            document.title = RoutineEdits.name(mainSkills: document.exercises.map { exercise in page.figures(exercise)?.mainSkill ?? mainSkills[exercise.templateID] })
        }
        keep(document, page.start)
    }

    private func keep(_ document: RoutineDocument, _ start: TrainStartPayload) {
        if document.exercises.isEmpty, document.revision == 0, saves[document.id] == nil, document.sourceRoutineID == nil {
            page = make(document, start, isChanged: true)
            return
        }
        var saves = self.saves[document.id] ?? RoutineSaves(saved: document.revision > 0 ? page?.document : nil)
        saves.changed(document, at: services.now())
        self.saves[document.id] = saves
        write(document.id)
        page = make(document, start, isChanged: true)
        changed(false)
        schedule(document.id)
    }

    func change(_ field: RoutineEdits.Field, set: UUID, of exercise: UUID) {
        let now = services.now()
        edit { document in
            guard let index = document.exercises.firstIndex(where: { $0.id == exercise }) else { return }
            document.exercises[index] = RoutineEdits.change(field, set: set, in: document.exercises[index], at: now)
        }
    }

    /// The name is whatever is typed. Nothing typed at all keeps the last one.
    func rename(_ title: String) {
        let title = String(title.replacingOccurrences(of: "\n", with: " ").prefix(RoutineDocument.titleLength.upperBound))
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        edit {
            $0.title = title
            $0.titleIsTyped = true
        }
    }

    /// The player has given an exercise of their own another name.
    func call(exercise templateID: String, _ name: String) { edit { $0 = $0.calling([templateID: name]) } }

    func addSet(to exercise: UUID) -> UUID? {
        var made: UUID?
        edit { document in
            guard let index = document.exercises.firstIndex(where: { $0.id == exercise }),
                  document.exercises[index].sets.count < LoggedWorkoutLimits.setsPerExercise,
                  document.exercises.reduce(0, { $0 + $1.sets.count }) < LoggedWorkoutLimits.sets else { return }
            let last = document.exercises[index].sets.last
            let set = RoutineDocument.PlannedSet(set: last?.set.with(kind: "normal") ?? LoggedSet(kind: "normal"), weightTypedAt: last?.weightTypedAt)
            document.exercises[index].sets.append(set)
            made = set.id
        }
        return made
    }

    /// The last set of an exercise takes the exercise with it.
    func removeSet(_ set: UUID, of exercise: UUID) {
        if page?.document.exercises.first(where: { $0.id == exercise })?.sets.map(\.id) == [set] { return remove(exercise: exercise) }
        edit { document in
            guard let index = document.exercises.firstIndex(where: { $0.id == exercise }) else { return }
            document.exercises[index].sets.removeAll { $0.id == set }
        }
    }

    func moveRest(of exercise: UUID, by seconds: Int) {
        edit { document in
            guard let index = document.exercises.firstIndex(where: { $0.id == exercise }) else { return }
            let rests = RoutineDocument.rests
            document.exercises[index].restSeconds = min(max(document.exercises[index].restSeconds + seconds, rests.lowerBound), rests.upperBound)
        }
    }

    func move(exercise: UUID, to place: Int) {
        edit { document in
            guard let from = document.exercises.firstIndex(where: { $0.id == exercise }) else { return }
            let moved = document.exercises.remove(at: from)
            document.exercises.insert(moved, at: min(max(0, place), document.exercises.count))
        }
    }

    func remove(exercise: UUID) {
        guard let before = page?.document, before.exercises.contains(where: { $0.id == exercise }) else { return }
        edit { $0.exercises.removeAll { $0.id == exercise } }
        guard let id = page?.document.id else { return }
        removed = .exercises(before.exercises, of: id)
        say(.exerciseRemoved)
    }

    /// At the end, in the order chosen, each with the sets it had last time.
    func add(_ listings: [TrainExerciseListing]) {
        guard let page, page.document.exercises.count + listings.count <= LoggedWorkoutLimits.exercises else { return }
        meet(listings)
        edit { document in document.exercises += listings.map { Self.filledIn($0, rest: nil) } }
        Task { await readFigures() }
    }

    /// Another in its place, with the rest the place had. Gives back what now stands there.
    func swap(exercise: UUID, for listing: TrainExerciseListing) -> UUID? {
        guard let old = page?.document.exercises.first(where: { $0.id == exercise }) else { return nil }
        meet([listing])
        var new = Self.filledIn(listing, rest: old.restSeconds)
        new.supersetID = old.supersetID
        edit { document in
            if let index = document.exercises.firstIndex(where: { $0.id == exercise }) { document.exercises[index] = new }
        }
        Task { await readFigures() }
        return new.id
    }

    private static func filledIn(_ listing: TrainExerciseListing, rest: Int?) -> RoutineDocument.Exercise {
        RoutineEdits.filledIn(templateID: listing.id, title: listing.title, entry: listing.entryKind, last: listing.last?.sets ?? [], rest: rest)
    }

    /// Something to go by for each until the server's own figures come.
    private func meet(_ listings: [TrainExerciseListing]) {
        guard var page else { return }
        let new = listings.filter { listing in !page.start.figures.exercises.contains { $0.templateID == listing.id } }
        for listing in new { mainSkills[listing.id] = listing.mainSkills.first }
        page.start = page.start.with(TrainFiguresPayload(player: page.start.figures.player, exercises: page.start.figures.exercises + new.map {
            TrainExerciseFigures(templateID: $0.id, title: $0.title, shortName: $0.shortName, mark: $0.mark, entryKind: $0.entryKind, shares: [],
                                 lastSets: $0.last?.sets ?? [], lastDoneAt: $0.last?.at)
        }))
        page.unpriced.formUnion(new.map(\.id))
        self.page = page
    }

    // MARK: - Deleting it

    /// Any routine. Nothing goes until the server has said so, because a routine
    /// that came back would be worse. True once it is gone.
    func delete() async -> Bool {
        guard let page else { return false }
        let asked = scope
        // Hevy's would stand in its place again if the player's version of it had not gone first.
        if page.document.sourceRoutineID != nil, saves[page.document.id]?.hasUnsent == true, await settled() == nil {
            if asked == scope { failedToDelete(page.document.id) }
            return false
        }
        let document = self.page?.document ?? page.document
        timers.removeValue(forKey: document.id)?.cancel()
        // One on its way would bring it back.
        await sending[document.id]?.value
        guard asked == scope, let client = services.client() else {
            if asked == scope { failedToDelete(document.id) }
            return false
        }
        do { try await client.deleteRoutine(id: document.id) } catch {
            if asked == scope { failedToDelete(document.id) }
            return false
        }
        guard asked == scope else { return false }
        timers.removeValue(forKey: document.id)?.cancel()
        saves[document.id] = nil
        try? services.files.removeRoutine(id: document.id, scope: scope)
        deleted.insert(document.id)
        removed = .routine(document)
        self.page = nil
        say(.routineDeleted)
        changed(true)
        return true
    }

    // MARK: - Its folder, and Hevy's version of it

    /// The server knows a routine by its own ID once a change to it has gone,
    /// and by Hevy's until then.
    private func settled() async -> (id: String, client: SkillsAPIClient)? {
        guard let page, let client = services.client() else { return nil }
        let document = page.document, asked = scope
        if saves[document.id]?.hasUnsent == true {
            timers.removeValue(forKey: document.id)?.cancel()
            await sending[document.id]?.value
            await send(document.id)
        }
        guard asked == scope, saves[document.id]?.hasUnsent != true else { return nil }
        return (document.id, client)
    }

    /// A change to the routine on the page goes now, and is waited for: the week
    /// is planned with the routine as the server has it.
    func settle() async { _ = await settled() }

    /// The one on the page. Nothing moves until the server has said so. True once it has.
    func move(to place: RoutineMoveRequest.Place) async -> Bool {
        let asked = scope
        // A ready-made one is kept nowhere until it is the player's own.
        if let page, StarterRoutines.isStarter(page.document.id) { keep(page.document.ownVersion(at: services.now()), page.start) }
        guard let (id, client) = await settled() else {
            if asked == scope { say(.notMoved) }
            return false
        }
        do {
            let folder = try await client.moveRoutine(id: id, to: place)
            guard asked == scope else { return false }
            say(.moved(folder?.title))
            changed(true)
            return true
        } catch {
            if asked == scope { notDone(error, id, .notMoved) }
            return false
        }
    }

    /// The same from the list, by the ID on its row.
    func move(_ id: String, to place: RoutineMoveRequest.Place) async -> Bool {
        if let page, isOnPage(id, page) { return await move(to: place) }
        let asked = scope
        var id = id
        do {
            if saves[id]?.hasUnsent == true {
                timers.removeValue(forKey: id)?.cancel()
                await sending[id]?.value
                await send(id)
            }
            guard asked == scope else { return false }
            guard saves[id]?.hasUnsent != true, let client = services.client() else {
                say(.notMoved)
                return false
            }
            if let starter = StarterRoutines.routine(id: id) {
                let now = services.now(), own = starter.document(at: now).ownVersion(at: now)
                _ = try await client.saveRoutine(own, baseRevision: 0)
                guard asked == scope else { return false }
                id = own.id
            }
            let folder = try await client.moveRoutine(id: id, to: place)
            guard asked == scope else { return false }
            say(.moved(folder?.title))
            changed(true)
            return true
        } catch {
            guard asked == scope else { return false }
            notDone(error, id, .notMoved)
            // The player's own by now, though it is in no folder yet.
            changed(true)
            return false
        }
    }

    /// Why a move or an answer did not go through: `kind` where there was no signal.
    private func notDone(_ error: any Error, _ id: String, _ kind: RoutineNotice) {
        switch error {
        case is XPForecastRoutineIsGone:
            if page?.document.id == id { page = nil }
            deleted.insert(id)
            say(.deletedElsewhere)
            changed(true)
        case is RoutineRefused:
            say(.refused)
            changed(true)
        default: say(kind)
        }
    }

    /// Nil with no signal, which it says, and when none waits any more. Then it
    /// has been answered: on another device, or here with the reply lost.
    func readHevysVersion() async -> HevyVersionPayload? {
        let asked = scope
        guard let id = page?.document.id, let client = services.client() else { return nil }
        do {
            let version = try await client.hevysVersion(id: id, energy: services.energy())
            return asked == scope ? version : nil
        } catch is XPForecastRoutineIsGone {
            if asked == scope { await readAnswered(id, client) }
        } catch {
            if asked == scope { say(.notOpened) }
        }
        return nil
    }

    /// A page that kept the player's version after Hevy's was taken would lose the next change to it.
    private func readAnswered(_ id: String, _ client: SkillsAPIClient) async {
        let asked = scope
        if saves[id]?.hasUnsent != true, let start = try? await client.trainStart(routineID: id, energy: services.energy()),
           asked == scope, let page, page.document.id == id, start.routineID != id {
            took(start, inPlaceOf: page.document)
            say(.hevysNow)
        }
        if asked == scope { changed(true) }
    }

    /// Hevy's is the routine now, and Undo brings the player's own back.
    private func took(_ start: TrainStartPayload, inPlaceOf mine: RoutineDocument) {
        timers.removeValue(forKey: mine.id)?.cancel()
        saves[mine.id] = nil
        try? services.files.removeRoutine(id: mine.id, scope: scope)
        removed = .routine(mine)
        services.files.keep(start: start, scope: scope)
        guard page?.document.id == mine.id else { return }
        asked = start.routineID
        page = make(start.routine, start, unpriced: [])
    }

    enum HevyAnswer { case done, changedAgain, notDone }

    /// Takes Hevy's version in place of the player's own, or keeps theirs. With
    /// no signal the page stays as it was, and the same answer may be sent again.
    func answerHevy(takes: Bool, version: HevyVersionPayload) async -> HevyAnswer {
        let asked = scope
        guard let (id, client) = await settled(), let mine = page?.document else {
            if asked == scope { say(.notChanged) }
            return .notDone
        }
        do { try await client.answerHevy(id: id, takes: takes, revision: version.revision) } catch {
            if asked == scope { notDone(error, id, .notChanged) }
            return error is RoutineRefused ? .changedAgain : .notDone
        }
        guard asked == scope else { return .notDone }
        if takes { took(version.start, inPlaceOf: mine) }
        answeredID = id
        say(takes ? .hevysNow : .yoursStays)
        changed(true)
        return .done
    }

    private func failedToDelete(_ id: String) {
        say(.notDeleted)
        schedule(id)
    }

    /// Puts back what the notice says is gone. One that fails keeps its Undo.
    func undo() async {
        guard let removed else { return }
        switch removed {
        case .exercises(let exercises, let id):
            guard page?.document.id == id else { return }
            clearNotice()
            edit { $0.exercises = exercises }
        case .routine(let document):
            let asked = scope, isVersion = notice?.kind == .hevysNow
            guard let client = services.client() else { return }
            fading?.cancel()
            var back = document
            do {
                back = try await client.restoreRoutine(id: document.id)
            } catch is XPForecastRoutineIsGone where document.isOwn {
                // It was deleted before the server ever had it.
                guard asked == scope else { return }
                var saves = RoutineSaves()
                var again = document
                again.revision = 0
                saves.changed(again, at: services.now())
                self.saves[document.id] = saves
                write(document.id)
                schedule(document.id)
            } catch {
                if asked == scope { fade() }
                return
            }
            guard asked == scope else { return }
            deleted.remove(document.id)
            clearNotice()
            // Theirs again on the page that shows Hevy's.
            if isVersion, let page, page.document.id == document.sourceRoutineID {
                self.asked = back.id
                replace(page, with: back)
                keepForStart(back)
            }
            changed(true)
        }
    }

    // MARK: - What the page says

    private func say(_ kind: RoutineNotice) {
        if !Self.canUndo(kind) { removed = nil }
        notice = Notice(kind: kind)
        fade()
    }

    private func fade() {
        fading?.cancel()
        guard let notice else { return }
        fading = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(notice.time)) } catch { return }
            if self?.notice == notice { self?.clearNotice() }
        }
    }

    private func clearNotice() {
        fading?.cancel()
        notice = nil
        removed = nil
    }

    // MARK: - Sending

    /// Tries everything that waits, once. Asked when the app opens and when the
    /// signal may be back.
    func send() async {
        for id in Array(saves.keys) { await send(id) }
        if page?.unpriced.isEmpty == false { await readFigures() }
    }

    private func write(_ id: String) {
        guard let saves = saves[id] else { return }
        try? services.files.write(saves, id: id, scope: scope)
    }

    private func schedule(_ id: String) {
        timers.removeValue(forKey: id)?.cancel()
        guard let date = saves[id]?.sendAt() else { return }
        let wait = date.timeIntervalSince(services.now())
        timers[id] = Task { [weak self] in
            if wait > 0 { do { try await Task.sleep(for: .seconds(wait)) } catch { return } }
            guard !Task.isCancelled else { return }
            await self?.send(id)
        }
    }

    private func send(_ id: String) async {
        guard let client = services.client(), let next = saves[id]?.sending() else { return }
        write(id)
        keepForStart(next.document)
        let asked = scope
        let task = Task {
            let answer = await Self.answer(client, next)
            guard asked == scope else { return }
            sending[id] = nil
            answered(answer, id)
        }
        sending[id] = task
        await task.value
    }

    private static func answer(_ client: SkillsAPIClient, _ next: (document: RoutineDocument, baseRevision: Int)) async -> RoutineSaves.Answer {
        do {
            return .saved(revision: try await client.saveRoutine(next.document, baseRevision: next.baseRevision))
        } catch let changed as RoutineChangedElsewhere {
            return .changedElsewhere(changed.routine)
        } catch is XPForecastRoutineIsGone {
            return .gone
        } catch is RoutineRefused {
            return .refused
        } catch {
            return .noAnswer
        }
    }

    private func answered(_ answer: RoutineSaves.Answer, _ id: String) {
        guard var saves = saves[id] else { return }
        saves.answered(answer, at: services.now())
        self.saves[id] = saves
        let isOnPage = page?.document.id == id
        switch answer {
        case .noAnswer:
            write(id)
            if isOnPage, !hasSaidUnsaved {
                hasSaidUnsaved = true
                say(.notSavedYet)
            }
            schedule(id)
            return
        case .saved:
            hasSaidUnsaved = false
            if isOnPage, page?.unpriced.isEmpty == false { Task { await readFigures() } }
        case .changedElsewhere(let newest):
            if isOnPage, let page { replace(page, with: newest) }
            say(.changedElsewhere)
        case .gone:
            if isOnPage { page = nil }
            deleted.insert(id)
            say(.deletedElsewhere)
        case .refused:
            if isOnPage, let page, let kept = saves.document { replace(page, with: kept) }
            say(.refused)
        }
        if saves.hasUnsent {
            write(id)
            schedule(id)
        } else {
            try? services.files.removeRoutine(id: id, scope: scope)
            if let kept = saves.document, answer != .gone { keepForStart(kept) }
            // Off the page there is nothing more to follow. On it, the revision is.
            if !isOnPage || answer == .gone || answer == .refused { self.saves[id] = nil }
            if case .saved(let revision) = answer, isOnPage, let page {
                var document = page.document
                document.revision = revision
                self.page = make(document, page.start, isChanged: true)
            }
            changed(true)
        }
    }

    private func replace(_ page: Page, with document: RoutineDocument) {
        self.page = make(document, page.start)
        let missing = Set(document.exercises.map(\.templateID)).subtracting(page.start.figures.exercises.map(\.templateID))
        guard !missing.isEmpty else { return }
        Task { await readFigures() }
    }

    /// The figures for every exercise on the page, when one is new to it.
    private func readFigures() async {
        guard let page, let client = services.client() else { return }
        var seen: Set<String> = []
        let ids = page.document.exercises.map(\.templateID).filter { seen.insert($0).inserted }, asked = page.document.id, now = services.now()
        guard let figures = try? await client.trainFigures(ids: ids, startedAt: now, at: now, energy: services.energy()),
              let page = self.page, page.document.id == asked else { return }
        // One added while this was being read keeps what it has.
        let missing = page.start.figures.exercises.filter { old in !figures.exercises.contains { $0.templateID == old.templateID } }
        let start = page.start.with(TrainFiguresPayload(player: figures.player, exercises: figures.exercises + missing))
        self.page = make(page.document, start, isChanged: page.isChanged, unpriced: page.unpriced.intersection(missing.map(\.templateID)))
        keepForStart(page.document)
    }

    /// For START from TRAIN on a day with no signal.
    private func keepForStart(_ document: RoutineDocument) {
        let names = [document.id, document.sourceRoutineID].compactMap { $0 }
        let start = page.flatMap { $0.document.id == document.id ? $0.start : nil }
            ?? names.lazy.compactMap { [services, scope] in services.files.keptStart(routineID: $0, scope: scope) }.first
        if let start { services.files.keep(start: start.carrying(document), scope: scope) }
    }
}

private extension TrainStartPayload {
    func with(_ figures: TrainFiguresPayload) -> TrainStartPayload {
        TrainStartPayload(schemaVersion: schemaVersion, routineID: routineID, title: title, exercises: exercises, figures: figures, lastXP: lastXP,
                          document: document, recentSeconds: recentSeconds, planID: planID)
    }
}
