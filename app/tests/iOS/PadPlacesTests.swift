import Foundation
@testable import Ironroad
import IronroadCore
import SwiftUI
import Testing

/// What the iPad's pages and the iPhone's keep between them.
@Suite("iPad places")
@MainActor
struct PadPlacesTests {
    private static func entry(_ id: String, xp: Double = 100) -> SkillLedgerEntryPayload {
        SkillLedgerEntryPayload(id: id, workoutID: "w-\(id)", workoutTitle: "Push A", occurredAt: Date(timeIntervalSince1970: 1_791_525_600),
                                exerciseIndex: 0, exerciseTitle: "Bench Press", setCount: 3, xp: xp, kind: "earned", detailsAvailable: true)
    }

    private static func ledger(_ ids: [String], hasMore: Bool = true, next: String? = "older") -> SkillLedgerPayload {
        SkillLedgerPayload(skill: "chest", displayName: "Chest", activeEffects: [], entries: ids.map { entry($0) },
                           hasMore: hasMore, nextCursor: next)
    }

    private static func settings() -> ConnectionSettings {
        ConnectionSettings(defaults: UserDefaults(suiteName: "pad-places-\(UUID().uuidString)")!, activatesConnectivity: false,
                           loadsStoredValues: false, bundledCredentials: { _ in nil })
    }

    @Test("A skill opened from the iPhone's grid starts with its adjustments folded")
    func adjustmentsFold() {
        let place = SkillsPlace()
        place.phonePath(in: UUID()).wrappedValue = [.skill(.endurance)]
        place.showsAdjustments = true
        // The tab was left and opened again, so this is a new opening.
        place.phonePath(in: UUID()).wrappedValue = [.skill(.prayer)]
        #expect(!place.showsAdjustments)
    }

    @Test("A set page is made again when its row has changed, and kept when it has not")
    func setPages() {
        let place = SkillsPlace(), settings = Self.settings()
        let first = place.setLedger(Self.entry("a"), skill: .chest, version: 1, settings: settings)
        #expect(place.setLedger(Self.entry("a"), skill: .chest, version: 1, settings: settings) === first)
        let changed = place.setLedger(Self.entry("a", xp: 140), skill: .chest, version: 1, settings: settings)
        #expect(changed !== first)
        #expect(changed.entry.xp == 140)
    }

    @Test("Reading the newest rows again keeps the older ones under them")
    func olderRowsStay() {
        let loaded = Self.ledger(["e", "d", "c", "b", "a"], hasMore: false, next: nil)
        let merged = Self.ledger(["f", "e", "d"]).reaching(loaded)
        #expect(merged.entries.map(\.id) == ["f", "e", "d", "c", "b", "a"])
        #expect(!merged.hasMore && merged.nextCursor == nil)
    }

    @Test("Older rows go when there may be others between them and the newest")
    func olderRowsGo() {
        let newest = Self.ledger(["z", "y"])
        #expect(newest.reaching(Self.ledger(["b", "a"])) == newest)
        #expect(newest.reaching(nil) == newest)
        #expect(newest.reaching(Self.ledger(["z", "y"])) == newest)
    }

    @Test("The pages inside a workout share its read, which ends when it is closed")
    func workoutPages() throws {
        let place = SkillsPlace(), settings = Self.settings(), path = place.phonePath(in: UUID())
        let run = SkillLedgerEntryPayload(id: "run", workoutID: "activity-1", workoutTitle: "Run", occurredAt: Date(timeIntervalSince1970: 1_791_525_600),
                                          exerciseIndex: nil, exerciseTitle: nil, setCount: 0, xp: 90, kind: "earned",
                                          detailsAvailable: false, parentWorkoutID: "w-1")
        let destination = try #require(SkillLedgerWorkoutDestination(entry: run))
        let workout = SkillsRoute.workout(.endurance, run)
        path.wrappedValue = [.skill(.endurance), workout]
        let read = place.workout(destination, run, skill: .endurance, settings: settings)
        path.wrappedValue = [.skill(.endurance), workout, .inWorkout(.endurance, run, .exercise(workout: "w-1", 0, under: nil))]
        #expect(place.workout(destination, run, skill: .endurance, settings: settings) === read)
        #expect(place.open(in: UUID()).pushed.isEmpty, "Another opening of the tab starts at the grid")
        path.wrappedValue = [.skill(.endurance), workout]
        #expect(place.workout(destination, run, skill: .endurance, settings: settings) === read)
        path.wrappedValue = [.skill(.endurance)]
        path.wrappedValue = [.skill(.endurance), workout]
        #expect(place.workout(destination, run, skill: .endurance, settings: settings) !== read)
    }

    @Test("The day chosen in Home's month stays under what it opened, and goes when the month is closed")
    func monthDay() {
        let place = HomePlace(), day = Date(timeIntervalSince1970: 1_791_525_600)
        place.open(.month)
        place.monthDay = day
        place.push(.session(planID: "p"))
        #expect(place.monthDay == day)
        place.back()
        #expect(place.monthDay == day)
        place.back()
        #expect(place.monthDay == nil)
    }

    @Test("A session that is done while its page is open leaves the month it was opened from")
    func goneSession() {
        let place = HomePlace(), day = Date(timeIntervalSince1970: 1_791_525_600)
        for rest in [[], [HomeRoute.sets(planID: "p", exerciseID: "e")]] {
            place.open(.month)
            place.monthDay = day
            place.push(.session(planID: "p"))
            rest.forEach(place.push)
            place.closeWhatIsGone()
            #expect(place.path == [.month] && place.monthDay == day)
        }
        place.open(.session(planID: "p"))
        place.closeWhatIsGone()
        #expect(place.path.isEmpty)
        place.open(.workout(id: "w"))
        place.push(.inWorkout(id: "w", .exercise(workout: "w", 0, under: nil)))
        place.closeWhatIsGone()
        #expect(place.path.isEmpty)
    }

    @Test("A workout's row is kept for its page until the page is closed, though it has left the Log")
    func keptWorkoutRow() throws {
        let place = HomePlace(), settings = Self.settings(), row = try #require(workoutHistoryFixture(id: "w").workouts.first)
        place.open(.workout(id: "w"))
        _ = place.workout("w", summary: row, settings: settings)
        place.push(.inWorkout(id: "w", .exercise(workout: "w", 0, under: nil)))
        _ = place.workout("w", summary: nil, settings: settings)
        #expect(place.summary(of: "w") == row && place.summary(of: "other") == nil)
        place.close()
        #expect(place.summary(of: "w") == nil)
    }

    @Test("The first forecast plays over the plan itself, not over a page that was open on it")
    func revealClosesTheDaysPage() {
        let plan = PlanPlace()
        plan.open(on: Date(timeIntervalSince1970: 1_791_525_600))
        plan.dayPage = .session(planID: "p")
        plan.showReveal()
        #expect(plan.showsReveal && plan.dayPage == nil && plan.isOpen)
    }

    @Test("What is open inside Home's workout is the same in both layouts, from one read that ends when it is closed")
    func pagesInsideHomesWorkout() {
        let place = HomePlace(), plan = PlanPlace(), settings = Self.settings()
        let exercise = HomeRoute.inWorkout(id: "w", .exercise(workout: "w", 0, under: nil))
        // On iPad, Home shows its latest workout before anything is opened.
        let read = place.workout("w", settings: settings)
        #expect(place.pages(inside: "w").wrappedValue.isEmpty)
        place.pages(inside: "w").wrappedValue = [exercise]
        #expect(place.pages(with: plan).wrappedValue == [.workout(id: "w"), exercise])
        #expect(place.workout("w", settings: settings) === read)
        place.pages(with: plan).wrappedValue = [.workout(id: "w")]
        #expect(place.pages(inside: "w").wrappedValue.isEmpty)
        #expect(place.workout("w", settings: settings) === read)
        place.close()
        #expect(place.workout("w", settings: settings) !== read)
    }

    @Test("Everything open while the week is planned is there again on the iPhone's layout")
    func pagesOverThePlan() {
        let place = HomePlace(), plan = PlanPlace(), day = Date(timeIntervalSince1970: 1_791_525_600)
        place.open(.month)
        plan.open(on: day)
        #expect(plan.arriveOnPad(scope: nil))
        plan.dayPage = .sets(planID: "p", exerciseID: "e")
        plan.openSet = HomeOpenSet(exerciseID: "e", index: 1, editsWeight: true)
        let pages = place.pages(with: plan)
        #expect(pages.wrappedValue == [.month, .plan(day: day), .planned(.session(planID: "p")), .planned(.sets(planID: "p", exerciseID: "e"))])
        pages.wrappedValue = pages.wrappedValue
        #expect(plan.openSet != nil, "The stack writing back what it was given changes nothing")
        pages.wrappedValue.removeLast()
        #expect(plan.dayPage == .session(planID: "p") && plan.openedOn == day)
        #expect(!plan.arriveOnPhone(on: nil, hasPicked: false), "The week stays where the iPad left it")
        pages.wrappedValue = [.month]
        #expect(!plan.isOpen && place.path == [.month])
    }

    private static func drop(_ id: String, isOnScreen: Bool) async -> PhoneSealedRewardDetail {
        let chest = SealedRewardOpening(SealedRewardReveal(reward: .sealed(dropID: id))!)
        await chest.open(connection: { 0 }, request: { .init(workoutID: $0, items: [], opened: true, duplicate: false) },
                         failureMessage: { _ in "" }, newItems: { _, _ in [] }, isOnScreen: { isOnScreen }, celebrate: { _ in },
                         opened: {}, refreshItemLog: {})?.value
        return PhoneSealedRewardDetail(title: "Workout", chest: chest, request: { _ in throw CancellationError() }, opened: {})
    }

    @Test("A chest opened while the Log was out of sight comes before the workout asked for on Home, and one seen does not",
          arguments: [false, true])
    func chestBeforeTheWorkout(isSeen: Bool) async {
        let place = LogPlace(tab: .lifts)
        place.open(await Self.drop("a", isOnScreen: isSeen), over: "a")
        place.arrive(at: "b")
        #expect(place.tab == .workouts && place.selection.workoutID == "b" && place.selection.isOpened)
        #expect((place.drop == nil) == isSeen)
    }

    @Test("Folding Settings away hides the keys and any world only looked at, and keeps the page and the code")
    func settingsFoldedAway() {
        let place = SettingsPlace(), settings = Self.settings()
        let form = place.form(for: UUID(), on: .pad, opensConnection: false, settings: settings)
        let address = form.serverURLString
        form.chosen = .connection
        form.setupCode = "half"
        form.showsDeveloperSettings = true
        form.showsIndividualKeys = true
        form.serverURLString = "https://elsewhere.invalid"
        place.wasFoldedAway()
        let next = place.form(for: UUID(), on: .pad, opensConnection: false, settings: settings)
        #expect(next === form && next.chosen == .connection && next.setupCode == "half")
        #expect(!next.showsDeveloperSettings && !next.showsIndividualKeys)
        #expect(next.serverURLString == address)
    }

    @Test("A refusal explains why on the Apple account page without asking for a code",
          arguments: [ShellLayout.Style.phone, .pad])
    func turnedAway(style: ShellLayout.Style) {
        let place = SettingsPlace(), settings = Self.settings(), presentation = UUID()
        place.form(for: presentation, on: style, opensConnection: true, settings: settings)
            .openFromWelcome(for: .production, saying: SignInProblem.notOpenYet.message, review: false)
        let shown = place.form(for: presentation, on: style, opensConnection: true, settings: settings)
        #expect(shown.chosen == .connection && !shown.showsSetupCode)
        #expect(!shown.showsDeveloperSettings, "It opened on the servers, the address and the keys")
        #expect(shown.worldToSignInTo == .production && shown.signIn.problem == SignInProblem.notOpenYet.message)
        place.wasFoldedAway()
        #expect(shown.signIn.problem == nil && !shown.showsSetupCode)
    }

    @Test("Only a full test server code can connect via App Review", arguments: [ShellLayout.Style.phone, .pad])
    func reviewAccess(style: ShellLayout.Style) throws {
        let suite = "PadPlacesTests.review." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let place = SettingsPlace()
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false,
            bundledCredentials: { _ in nil }, phoneProfileLoader: { .missing }, phoneProfileWriter: { _ in 0 })
        let form = place.form(for: UUID(), on: style, opensConnection: true, settings: settings)
        form.openFromWelcome(for: .production, saying: nil, review: true)
        #expect(form.showsSetupCode && !form.showsDeveloperSettings)
        func code(_ url: String, write: String = "write") throws -> String {
            try SetupCode.encode(.init(urlString: url, readKey: "read", appWriteKey: write, notificationWriteKey: "notify"))
        }
        for wrong in try [code(ServerWorld.production.defaultURLString), code("https://elsewhere.invalid"),
                          code(ServerWorld.dev.defaultURLString, write: "")] {
            #expect(form.apply(wrong) == .refused)
            #expect(settings.configuration == nil)
            #expect(form.pendingReplacement == nil)
        }
        let testCode = try code(ServerWorld.dev.defaultURLString)
        #expect(form.apply(testCode) == .connected(canWrite: true))
        #expect(settings.serverURLString == ServerWorld.dev.defaultURLString)
        place.wasFoldedAway()
        #expect(!form.showsSetupCode)
    }

    /// As `PhoneRootScreen.openBodyWeight` does it.
    @Test("A lift that waits for the player's weight opens Settings where that is given, and keeps what was half typed",
          arguments: [ShellLayout.Style.phone, .pad])
    func whereTheWeightIsGiven(style: ShellLayout.Style) {
        let place = SettingsPlace(), settings = Self.settings(), before = UUID(), presentation = UUID()
        let old = place.form(for: before, on: style, opensConnection: false, settings: settings)
        old.setupCode = "half"
        place.form(for: presentation, on: style, opensConnection: false, settings: settings).chosen = .bodyWeight
        let shown = place.form(for: presentation, on: style, opensConnection: false, settings: settings)
        #expect(shown.chosen == .bodyWeight && shown.phonePath.last == .bodyWeight)
        #expect(shown.setupCode == (style == .pad ? "half" : ""))
    }

    @Test("Five taps on the build number put Developer settings away on this device, and five more bring them back")
    func developerSettingsPutAway() throws {
        let suite = "PadPlacesTests.developer." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = Self.settings(), form = SettingsForm(settings: settings, defaults: defaults)
        func tap(_ times: Int) { for _ in 0..<times { form.tapBuildNumber() } }
        form.showsDeveloperSettings = true
        tap(4)
        #expect(form.offersDeveloperSettings && form.developerNote == nil)
        tap(1)
        #expect(!form.offersDeveloperSettings && form.developerNote == SettingsCopy.developerHidden)
        // Remembered here, and the reviewer can still use the test server.
        let next = SettingsForm(settings: settings, defaults: defaults)
        #expect(!next.offersDeveloperSettings)
        next.openFromWelcome(for: .production, saying: nil, review: true)
        #expect(next.showsSetupCode && !next.offersDeveloperSettings)
        // Four taps and a fifth another day are not five taps.
        tap(4)
        form.putAway()
        tap(1)
        #expect(!form.offersDeveloperSettings && form.developerNote == nil)
        tap(4)
        #expect(form.offersDeveloperSettings && form.developerNote == SettingsCopy.developerShown)
    }

    @Test("The weight box empties for its own reading, and keeps what was typed since for another's")
    func weightConfirmed() {
        let entry = WeightEntry()
        entry.kilogramsText = "82.3"
        entry.wasConfirmed("mass-old")
        entry.wasConfirmed(nil)
        #expect(entry.kilogramsText == "82.3")
        entry.sentReadingID = "mass-new"
        entry.wasConfirmed("mass-old")
        #expect(entry.kilogramsText == "82.3")
        entry.wasConfirmed("mass-new")
        #expect(entry.kilogramsText.isEmpty && entry.sentReadingID == nil)
    }

    @Test("A time picked for a weight that was never typed goes when Body weight is left, and one with its weight stays",
          arguments: ["", "82.3"])
    func unusedPick(typed: String) {
        let form = SettingsForm(settings: Self.settings(), opens: .bodyWeight)
        let yesterday = Date(timeIntervalSinceNow: -86_400)
        form.weight.kilogramsText = typed
        form.weight.pick(yesterday)
        form.chosen = .bodyWeight
        #expect(form.weight.pickedAt == yesterday)
        form.chosen = .fadingSpeed
        #expect(form.weight.pickedAt == (typed.isEmpty ? nil : yesterday))
    }

    @Test("What the last setup code did is not said again the next time Settings is opened")
    func setupCodeAnswer() {
        let place = SettingsPlace(), settings = Self.settings()
        let form = place.form(for: UUID(), on: .pad, opensConnection: false, settings: settings)
        #expect(form.apply("not a code") == .refused)
        #expect(form.setupCodeFailed && form.setupCodeMessage != nil)
        place.wasFoldedAway()
        #expect(!form.setupCodeFailed && form.setupCodeMessage == nil && form.pendingReplacement == nil)
    }

    @Test("Saving a player's own keys again from the page keeps the name their files are under")
    func savingKeepsTheAccount() throws {
        let suite = "PadPlacesTests.account." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false,
            bundledCredentials: { _ in nil }, phoneProfileLoader: { .missing }, phoneProfileWriter: { _ in 0 })
        #expect(settings.save(serverURLString: "https://account.invalid", readKey: "irk1_first", appWriteKey: "irk1_first-write",
                              notificationWriteKey: "irk1_first-notice", accountTag: String(repeating: "a", count: 64),
                              appleUserID: "apple-user-fixture"))
        let scope = settings.accountScope
        #expect(scope != RecoveryEnergyScopeIdentity.unconfigured)
        let form = SettingsForm(settings: settings, opens: .connection)
        form.notificationWriteKey = "irk1_first-other"
        #expect(form.save())
        #expect(settings.accountScope == scope && settings.appleUserID == "apple-user-fixture")
        #expect(settings.notificationWriteKey == "irk1_first-other")
    }

    @Test("A sheet waits while its page is behind another, and is not taken for closed")
    func sheetsWait() {
        var open: Int? = 3
        let sheet = Binding(get: { open }, set: { open = $0 })
        #expect(sheet.waiting(unless: true).wrappedValue == 3)
        let behind = sheet.waiting(unless: false)
        #expect(behind.wrappedValue == nil)
        behind.wrappedValue = nil
        #expect(open == 3)
        sheet.waiting(unless: true).wrappedValue = nil
        #expect(open == nil)
    }

    @Test("The exercise a session opened at is kept until another page is opened")
    func openingExercise() {
        let place = HomePlace()
        place.open(.session(planID: "a"))
        place.opened(at: "bench")
        place.open(.session(planID: "a"))
        #expect(place.openingExerciseID == "bench", "The same page again is no change.")
        place.choose(exerciseID: "row", planID: "a")
        #expect(place.openingExerciseID == nil)
    }

    @Test("Sets opened from planning the week are found again over their session, with the open one, when the window changes")
    func plannedSets() {
        let plan = PlanPlace(), session = PlanPlace.DayPage.session(planID: "plan")
        let sets = PlanPlace.DayPage.sets(planID: "plan", exerciseID: "bench")
        let row = HomeOpenSet(exerciseID: "bench", index: 1, editsWeight: false)
        _ = plan.arriveOnPad(scope: nil)
        plan.dayPage = sets
        plan.openSet = row
        _ = plan.arriveOnPhone(on: nil, hasPicked: false)
        #expect(plan.dayPage?.path == [session, sets] && plan.openSet == row)
        plan.dayPage = session
        #expect(plan.dayPage?.path == [session] && plan.openSet == nil)
        plan.dayPage = sets
        // Its week no longer has the session.
        plan.forgetMissingSession(in: nil)
        #expect(plan.dayPage == nil)
    }

    @Test("Something of the bag's is under way only while it is open or half done")
    func kitUnderWay() {
        let place = KitPlace()
        place.choose(.held("bag:lamp_lesser"))
        #expect(!place.isUnderWay)
        place.mixingFrom = ItemID(rawValue: "creatine_shake")
        #expect(place.isUnderWay)
        place.mixingFrom = nil
        place.showsOverflow = true
        #expect(place.isUnderWay)
        place.showsOverflow = false
        place.showsStall = true
        #expect(place.isUnderWay)
        place.clear()
        #expect(!place.isUnderWay)
    }

    @Test("Clearing what is open closes the workout's page and leaves the workout going")
    func workoutOutlivesItsPlace() async throws {
        let place = ShellPlace(), client = SkillsAPIClient(
            baseURL: URL(string: "https://example.invalid")!, readKey: "read", transport: { request in
                (try APIJSONCoding.encode(TrainFixture.start),
                 HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            })
        let store = LiveWorkoutStore(.init(client: { client }, scope: { "one" }, energy: { nil }, isReady: true,
                                           defaults: UserDefaults(suiteName: "pad-places-\(UUID().uuidString)")!,
                                           files: LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory
                                               .appendingPathComponent("pad-places-\(UUID().uuidString)"))))
        try await store.start(routineID: "push-a")
        place.train.isWorkoutOpen = true
        place.train.isRoutineOpen = true
        place.clear()
        #expect(!place.train.isWorkoutOpen && !place.train.isRoutineOpen)
        #expect(store.workout != nil)
    }
}
