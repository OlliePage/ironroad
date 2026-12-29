import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
struct PhoneDiaryStoreTests {
    private static func task(id: String, completedAt: Date? = nil, evidence: String? = nil) -> DiaryTaskPayload {
        DiaryTaskPayload(id: id, text: "Bench press your body mass for 5 repetitions", detail: nil,
                        completedAt: completedAt, evidence: evidence, progress: nil, strike: nil)
    }

    private static func book(taskDone: Bool) -> DiariesPayload {
        let tasks = [Self.task(id: "t1", completedAt: taskDone ? Date(timeIntervalSince1970: 100) : nil,
                               evidence: taskDone ? "Bench Press (Barbell), 80 kg × 5" : nil)]
        let tier = DiaryTierPayload(tier: .easy, name: "Easy", tasks: tasks, completedCount: taskDone ? 1 : 0,
                                    taskCount: 1, reward: DiaryRewardPayload(items: [], claimable: false, claimedAt: nil))
        let diary = DiaryPayload(id: "barbell", name: "Barbell", motto: "Iron sharpens iron.", icon: "barbell",
                                 tiers: [tier])
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [diary], notices: [])
    }

    /// A deterministic, lowercase, valid-UUID outing id — review N5: the
    /// server's `DiaryOutingPayload.validate` refuses anything else
    /// (`invalid_id`), so a fixture using `"hike-1"` was never something the
    /// real route would have accepted in the first place.
    private static func outingID(_ index: Int) -> String {
        String(format: "00000000-0000-0000-0000-%012d", index)
    }

    @Test("Strike and restore call the right route exactly once, and refresh the book from its reply")
    func strikeAndRestoreCallTheirRoute() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let calls = CallRecorder()
        let struckBook = Self.book(taskDone: false)
        let doneBook = Self.book(taskDone: true)
        let store = PhoneDiaryStore(
            settings: settings, initialBook: doneBook,
            strike: { _, _, _, taskID in await calls.record("strike", taskID); return struckBook },
            restore: { _, _, _, taskID in await calls.record("restore", taskID); return doneBook }
        )
        await store.untick("t1")
        #expect(await calls.all(named: "strike") == ["t1"])
        #expect(store.book?.diaries.first?.tiers.first?.tasks.first?.isComplete == false)
        await store.restoreTask("t1")
        #expect(await calls.all(named: "restore") == ["t1"])
        #expect(store.book?.diaries.first?.tiers.first?.tasks.first?.isComplete == true)
    }

    @Test("A whole diary earns the skills their border, and taking a task back loses it")
    func wholeDiaryEarnsTheBorder() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let struckBook = Self.book(taskDone: false)
        let store = PhoneDiaryStore(settings: settings, initialBook: Self.book(taskDone: true),
                                    strike: { _, _, _, _ in struckBook })
        #expect(store.hasWholeDiary)
        await store.untick("t1")
        #expect(!store.hasWholeDiary)
        #expect(!PhoneDiaryStore(settings: settings).hasWholeDiary, "nothing has been read")
    }

    /// Review finding 14: the first test only ever calls `untick` once,
    /// serially, so `pendingTaskIDs` — the guard that is supposed to make a
    /// double tap safe — was never actually exercised by a second call
    /// arriving while the first was still in flight. This one holds the
    /// first call open with `AsyncGate` and fires a genuine second tap
    /// against it.
    @Test("A double tap on the same task calls the route only once, while the first call is still in flight")
    func doubleTapCallsRouteOnlyOnce() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let calls = CallRecorder()
        let doneBook = Self.book(taskDone: true)
        let struckBook = Self.book(taskDone: false)
        let gate = AsyncGate()
        let store = PhoneDiaryStore(
            settings: settings, initialBook: doneBook,
            strike: { _, _, _, taskID in
                await calls.record("strike", taskID)
                return await gate.waitThenReturn(struckBook)
            }
        )
        let first = Task { await store.untick("t1") }
        await gate.waitUntilFetchStarted()
        // The first call is in flight (`pendingTaskIDs` already holds
        // "t1"); a second tap arriving now must be a genuine no-op.
        await store.untick("t1")
        #expect(await calls.all(named: "strike") == ["t1"])
        await gate.release()
        await first.value
        #expect(await calls.all(named: "strike") == ["t1"])
        #expect(store.book?.diaries.first?.tiers.first?.tasks.first?.isComplete == false)
    }

    @Test("A failed untick springs the row back: the book stays exactly as it was, with a short message")
    func offlineSpringBack() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let doneBook = Self.book(taskDone: true)
        let store = PhoneDiaryStore(
            settings: settings, initialBook: doneBook,
            strike: { _, _, _, _ in throw SkillsAPIError.transport }
        )
        await store.untick("t1")
        #expect(store.book == doneBook)
        #expect(store.book?.diaries.first?.tiers.first?.tasks.first?.isComplete == true)
        #expect(store.actionMessage == DiaryCopy.swipeOfflineMessage)
    }

    /// The diary celebration's Claim now reuses this exact claim, per
    /// DESIGN.md §3 ("Claiming uses the diary's existing idempotent claim,
    /// so a double tap pays once"), but reports success/failure instead of
    /// writing `actionMessage`, so it can show its own offline line.
    @Test("claimForCelebration reports success and refreshes the book")
    func claimForCelebrationSucceeds() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let doneBook = Self.book(taskDone: true)
        let store = PhoneDiaryStore(
            settings: settings, initialBook: doneBook,
            fetchDiaries: { _, _ in doneBook },
            claim: { _, _, _, diary, tier in
                DiaryRewardClaimReceipt(diary: diary, tier: tier, items: [], claimedAt: Date(), duplicate: false)
            }
        )
        let outcome = await store.claimForCelebration(diary: "barbell", tier: .easy)
        #expect(outcome == .succeeded)
        #expect(store.actionMessage == nil)
    }

    @Test("claimForCelebration reports failure without writing the swipe row's offline message")
    func claimForCelebrationFails() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let doneBook = Self.book(taskDone: true)
        let store = PhoneDiaryStore(
            settings: settings, initialBook: doneBook,
            claim: { _, _, _, _, _ in throw SkillsAPIError.transport }
        )
        let outcome = await store.claimForCelebration(diary: "barbell", tier: .easy)
        #expect(outcome == .failed)
        // The celebration reads its own offline line from this false
        // return, not from `actionMessage` (which `claim(diary:tier:)`
        // writes instead) — the Achievements list's own row is unaffected.
        #expect(store.actionMessage == nil)
    }

    /// Coordinator review 28 Sep, should-fix 7: a second claim of the same
    /// tier landing while the first is still in flight must never be read
    /// as a network failure — that turned a same-tier double tap into a
    /// false "couldn't reach the server" even though the first call was
    /// genuinely succeeding.
    @Test("A same-tier claim already in flight reports .inFlight, not .failed")
    func claimForCelebrationReportsInFlight() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let doneBook = Self.book(taskDone: true)
        let gate = AsyncStream<Void>.makeStream()
        let store = PhoneDiaryStore(
            settings: settings, initialBook: doneBook,
            claim: { _, _, _, diary, tier in
                var iterator = gate.stream.makeAsyncIterator()
                _ = await iterator.next()
                return DiaryRewardClaimReceipt(diary: diary, tier: tier, items: [], claimedAt: Date(), duplicate: false)
            }
        )
        async let first = store.claimForCelebration(diary: "barbell", tier: .easy)
        try await Task.sleep(for: .milliseconds(50))
        let second = await store.claimForCelebration(diary: "barbell", tier: .easy)
        #expect(second == .inFlight)
        gate.continuation.yield(())
        let firstResult = await first
        #expect(firstResult == .succeeded)
    }

    @Test("The cached book on disk shows before the network answers, so the tab opens at once and reads offline")
    func cachedBookShownBeforeNetworkAnswers() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        let persistence = PhoneDiaryPersistence(rootOverride: root)
        let cachedBook = Self.book(taskDone: true)
        try await persistence.save(cachedBook, scope: RecoveryEnergyScopeIdentity.make(
            baseURL: settings.cacheBaseURL, readKey: settings.readKey))

        let gate = AsyncGate()
        let store = PhoneDiaryStore(
            settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in await gate.waitThenReturn(Self.book(taskDone: false)) }
        )
        let refreshTask = Task { await store.refresh() }
        await gate.waitUntilFetchStarted()
        #expect(store.book == cachedBook)
        await gate.release()
        await refreshTask.value
        #expect(store.book == Self.book(taskDone: false))
    }

    @Test("A saved book never celebrates: another device may have done it since")
    func aSavedBookNeverCelebratesBeforeTheServerAnswers() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        let plain = Self.book(taskDone: true)
        let withNotice = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: plain.diaries, notices: [
            .init(taskID: "t1", diary: "barbell", tier: .easy, completedAt: Date(timeIntervalSince1970: 100),
                  message: "Done", tierMessage: nil)])
        let persistence = PhoneDiaryPersistence(rootOverride: root)
        try await persistence.save(withNotice, scope: RecoveryEnergyScopeIdentity.make(
            baseURL: settings.cacheBaseURL, readKey: settings.readKey))
        let gate = AsyncGate()
        let store = PhoneDiaryStore(settings: settings, persistence: persistence,
                                    fetchDiaries: { _, _ in await gate.waitThenReturn(withNotice) })
        let refreshTask = Task { await store.refresh() }
        await gate.waitUntilFetchStarted()
        #expect(store.book?.diaries == plain.diaries && store.book?.notices.isEmpty == true)
        await gate.release()
        await refreshTask.value
        #expect(store.book?.notices.count == 1)
    }

    /// Opening a chest reads the book again, and the player can close the
    /// celebration while that read is on its way.
    @Test("A read that began before a notice was marked seen does not bring it back")
    func anOlderReadDoesNotBringASeenNoticeBack() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let withNotice = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: Self.book(taskDone: true).diaries, notices: [
            .init(taskID: "t1", diary: "barbell", tier: .easy, completedAt: Date(timeIntervalSince1970: 100),
                  message: "Done", tierMessage: nil)])
        let gate = AsyncGate()
        let store = PhoneDiaryStore(settings: settings, persistence: PhoneDiaryPersistence(rootOverride: root),
                                    initialBook: withNotice, fetchDiaries: { _, _ in await gate.waitThenReturn(withNotice) },
                                    seen: { _, _, _, ids in DiaryAcknowledgementReceipt(acknowledged: ids.count) })
        let refreshTask = Task { await store.refresh() }
        await gate.waitUntilFetchStarted()
        #expect(await store.markNoticesSeen(taskIDs: ["t1"]))
        await gate.release()
        await refreshTask.value
        #expect(store.book?.diaries == withNotice.diaries && store.book?.notices.isEmpty == true)
    }

    /// Review finding 1: the switch must show only for a definite "diaries
    /// are on" answer (live, or a cache saved from one) — never for
    /// `.unknown` (unconfigured, never yet fetched), a transport failure, a
    /// timeout, or a 404 from a server that predates this route, since none
    /// of those is evidence the feature is on.
    @Test("The switch shows only for a definite \"diaries are on\" answer, and a later \"off\" answer clears the cache")
    func switchShowsOnlyWhenDefinitelyOn() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = PhoneDiaryPersistence(rootOverride: root)
        let settings = ConnectionSettings.preview()

        let unconfigured = PhoneDiaryStore(settings: settings, persistence: persistence, fetchDiaries: { _, _ in
            Issue.record("must not fetch while unconfigured"); throw SkillsAPIError.notConfigured
        })
        await unconfigured.refresh()
        #expect(!unconfigured.showsAchievementsSwitch)

        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"

        let transportFailureStore = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in throw SkillsAPIError.transport })
        await transportFailureStore.refresh()
        #expect(!transportFailureStore.showsAchievementsSwitch)

        let notFoundStore = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in throw SkillsAPIError.server(status: 404) })
        await notFoundStore.refresh()
        #expect(!notFoundStore.showsAchievementsSwitch)

        let onBook = Self.book(taskDone: true)
        let onStore = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in onBook })
        await onStore.refresh()
        #expect(onStore.showsAchievementsSwitch)

        // A later definite "off" answer hides the switch again, and deletes
        // the cache the "on" answer just saved: a stale cache must never
        // resurface as "available" on a future offline launch.
        let offStore = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in throw SkillsAPIError.diariesDisabled })
        await offStore.refresh()
        #expect(!offStore.showsAchievementsSwitch)
        #expect(offStore.book == nil)

        let afterOffTransportFailure = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in throw SkillsAPIError.transport })
        await afterOffTransportFailure.refresh()
        #expect(!afterOffTransportFailure.showsAchievementsSwitch)
        #expect(afterOffTransportFailure.book == nil)
    }

    /// Review I-5 (PR #318, 5 Oct 2026): unconnected, `refresh()` returns
    /// before asking the server, so availability stayed unknown and
    /// Achievements said "The diaries are not switched on yet." with no way
    /// to connect. Only the server's own answer may say they are off.
    @Test("Unconnected Achievements asks to connect; only the server's answer says the diaries are off")
    func emptyStateFollowsTheConnection() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = PhoneDiaryPersistence(rootOverride: root)
        let unconnected = PhoneDiaryStore(settings: ConnectionSettings.preview(), persistence: persistence,
            fetchDiaries: { _, _ in Issue.record("an unconnected store must not fetch"); throw SkillsAPIError.notConfigured })
        await unconnected.refresh()
        #expect(unconnected.emptyState == .notConnected)

        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        let off = PhoneDiaryStore(settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in throw SkillsAPIError.diariesDisabled })
        await off.refresh()
        #expect(off.emptyState == .switchedOff)

        let unreachable = PhoneDiaryStore(settings: settings,
            persistence: PhoneDiaryPersistence(rootOverride: root.appendingPathComponent("other")),
            fetchDiaries: { _, _ in throw SkillsAPIError.transport })
        await unreachable.refresh()
        #expect(unreachable.emptyState == .unavailable)
    }

    /// Review finding 2, second half: uploading must never even ask Health
    /// for outings while the server has diaries off — there would be
    /// nowhere for the server to put them, and it would be evidence-free
    /// network activity for no reason.
    @Test("Nothing uploads to Health while diaries are off, even with Health enabled")
    func noUploadWhileDiariesOff() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let queryRecorder = OutingQueryRecorder()
        let submitRecorder = SubmittedOutingsRecorder()
        // Review N5: a real server rejects an id that isn't a UUID
        // (`DiaryOutingPayload.validate`'s `invalid_id`), so these fixtures
        // use ids the server would actually accept.
        let health = FakeHealthOutingReader(outings: [
            DiaryOutingPayload(id: Self.outingID(1), kind: .hiking, startedAt: Date(),
                              endedAt: Date().addingTimeInterval(1_800), durationSeconds: 1_800,
                              distanceMetres: nil, ascentMetres: 120)
        ], recorder: queryRecorder)
        let store = PhoneDiaryStore(
            settings: settings, fetchDiaries: { _, _ in throw SkillsAPIError.diariesDisabled },
            healthEnabled: { true }, health: health,
            submitOutings: { _, _, _, outings in
                await submitRecorder.record(outings)
                return DiaryOutingReceipt(recorded: outings.count, duplicates: 0, conflicts: [], newlyCompleted: [])
            }
        )
        await store.refresh()
        #expect(await !queryRecorder.wasQueried)
        #expect(await submitRecorder.all().isEmpty)
    }

    /// Review finding 2, first half: once a refresh confirms diaries are
    /// on, the Health outings the Hills, Water and Mobility diaries need
    /// upload, and a second refresh does not resend one the ledger already
    /// has recorded.
    @Test("Health outings upload once a refresh confirms diaries are on, and are not resent on a later refresh")
    func uploadsHealthOutingsOnceDiariesAreOn() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let ledger = PhoneDiaryOutingLedger(rootOverride: root)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let onBook = Self.book(taskDone: true)
        let outingID = Self.outingID(2)
        let outing = DiaryOutingPayload(
            id: outingID, kind: .hiking, startedAt: Date(timeIntervalSince1970: 100),
            endedAt: Date(timeIntervalSince1970: 2_000), durationSeconds: 1_900,
            distanceMetres: 8_000, ascentMetres: 350
        )
        let health = FakeHealthOutingReader(outings: [outing], recorder: nil)
        let submitRecorder = SubmittedOutingsRecorder()
        let store = PhoneDiaryStore(
            settings: settings, fetchDiaries: { _, _ in onBook },
            healthEnabled: { true }, health: health, outingLedger: ledger,
            submitOutings: { _, _, _, outings in
                await submitRecorder.record(outings)
                return DiaryOutingReceipt(recorded: outings.count, duplicates: 0, conflicts: [], newlyCompleted: [])
            }
        )
        await store.refresh()
        #expect(await submitRecorder.all().map(\.id) == [outingID])

        // A second refresh sees the same Health outing again (Health always
        // returns everything in the lookback window), but the ledger has
        // already recorded it, so nothing is resubmitted.
        await store.refresh()
        #expect(await submitRecorder.all().map(\.id) == [outingID])
    }

    @Test("Workouts from before Ironroad go once, when the server asks, with only when, how far and how long")
    func sendsOlderWorkoutsOnce() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let began = Date(timeIntervalSince1970: 1_780_000_000)
        func outing(_ index: Int, _ kind: DiaryOutingKind, daysBefore: Double, metres: Double? = 5_000) -> DiaryOutingPayload {
            let end = began.addingTimeInterval(-daysBefore * 86_400)
            return DiaryOutingPayload(id: Self.outingID(index), kind: kind, startedAt: end.addingTimeInterval(-1_800), endedAt: end,
                                      durationSeconds: 1_700, distanceMetres: metres, ascentMetres: 40)
        }
        // More than one batch of runs, and four that cannot be raced.
        let runs = (1...60).map { outing($0, .running, daysBefore: Double($0)) }
        let others = [outing(61, .hiking, daysBefore: 5), outing(62, .yoga, daysBefore: 6, metres: nil),
                      outing(63, .running, daysBefore: 7, metres: nil), outing(64, .rowing, daysBefore: 8, metres: 0)]
        let health = DatedHealthOutings(all: runs + others)
        let sent = SubmittedOutingsRecorder()
        let calls = CallCounter()
        func store(asked: Bool, on: Bool = true, failingCall: Int? = nil) -> PhoneDiaryStore {
            let book = DiariesPayload(catalogueVersion: 1, evidenceSince: began, diaries: [], notices: [],
                                      wantsOlderOutings: asked ? true : nil)
            return PhoneDiaryStore(
                settings: settings, persistence: PhoneDiaryPersistence(rootOverride: root.appendingPathComponent("cache")),
                fetchDiaries: { _, _ in book }, healthEnabled: { on }, health: health,
                outingLedger: PhoneDiaryOutingLedger(rootOverride: root.appendingPathComponent("ledger")),
                submitOutings: { _, _, _, outings in
                    if await calls.increment() == failingCall { throw URLError(.notConnectedToInternet) }
                    await sent.record(outings)
                    return DiaryOutingReceipt(recorded: outings.count, duplicates: 0, conflicts: [], newlyCompleted: [])
                })
        }

        func visit(_ store: PhoneDiaryStore) async {
            await store.refresh()
            await store.olderOutingsTask?.value
        }

        await visit(store(asked: false))
        await visit(store(asked: true, on: false))
        #expect(await sent.all().isEmpty)

        // The signal goes after the first batch, so the next visit sends them all.
        await visit(store(asked: true, failingCall: 2))
        #expect(await sent.all().count == 50)
        // Left at once: the page's own task is cancelled, and the send goes on.
        let last = store(asked: true)
        await Task { await last.refresh(); withUnsafeCurrentTask { $0?.cancel() } }.value
        #expect(!last.isLoading)
        await last.olderOutingsTask?.value
        let all = await sent.all()
        #expect(all.count == 110)
        #expect(Set(all.map(\.id)) == Set(runs.map(\.id)))
        #expect(all.allSatisfy { $0.ascentMetres == nil && $0.distanceMetres == 5_000 && $0.durationSeconds == 1_700 })

        await visit(store(asked: true))
        #expect(await sent.all().count == 110)
    }

    /// Two players who sign in on one phone read the same Health.
    @Test("An outing goes to the diary of the player it was read for, and never to the next one to sign in")
    func outingsStayWithTheirPlayer() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        let began = Date(timeIntervalSince1970: 1_780_000_000)
        func run(_ index: Int, hours: Double) -> DiaryOutingPayload {
            let end = began.addingTimeInterval(hours * 3_600)
            return DiaryOutingPayload(id: Self.outingID(index), kind: .running, startedAt: end.addingTimeInterval(-1_800),
                                      endedAt: end, durationSeconds: 1_700, distanceMetres: 5_000, ascentMetres: nil)
        }
        let older = run(1, hours: -48), first = run(2, hours: 1), second = run(3, hours: 2)
        let sent = CallRecorder()
        func visit(_ player: String, health: [DiaryOutingPayload], hasSignal: Bool = true) async {
            settings.readKey = "\(player)-read"
            settings.appWriteKey = player
            let book = DiariesPayload(catalogueVersion: 1, evidenceSince: began, diaries: [], notices: [], wantsOlderOutings: true)
            let store = PhoneDiaryStore(
                settings: settings, persistence: PhoneDiaryPersistence(rootOverride: root.appendingPathComponent("cache")),
                fetchDiaries: { _, _ in book }, healthEnabled: { true }, health: DatedHealthOutings(all: health),
                outingLedger: PhoneDiaryOutingLedger(rootOverride: root.appendingPathComponent("ledger")),
                submitOutings: { _, _, writeKey, outings in
                    guard hasSignal else { throw URLError(.notConnectedToInternet) }
                    for outing in outings { await sent.record(writeKey, outing.id) }
                    return DiaryOutingReceipt(recorded: outings.count, duplicates: 0, conflicts: [], newlyCompleted: [])
                })
            await store.refresh()
            await store.olderOutingsTask?.value
        }

        // Read for Ann, whose signal goes before they are sent.
        await visit("ann", health: [older, first], hasSignal: false)
        await visit("ben", health: [older, first, second])
        #expect(await sent.all(named: "ben") == [second.id])
        await visit("ann", health: [older, first, second])
        #expect(await sent.all(named: "ann") == [first.id, older.id])
        #expect(await sent.all(named: "ben") == [second.id])
    }

    @Test("A player who signs in as the last one's book arrives is sent none of their outings")
    func signingInAsTheBookArrives() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "ann-read"
        settings.appWriteKey = "ann"
        let book = Self.book(taskDone: false)
        let hike = DiaryOutingPayload(id: Self.outingID(1), kind: .hiking, startedAt: Date(timeIntervalSince1970: 100),
                                      endedAt: Date(timeIntervalSince1970: 2_000), durationSeconds: 1_900,
                                      distanceMetres: 8_000, ascentMetres: 350)
        let start = Date(), clock = Clock(start)
        let sent = CallRecorder()
        let store = PhoneDiaryStore(
            settings: settings, persistence: PhoneDiaryPersistence(rootOverride: root.appendingPathComponent("cache")),
            fetchDiaries: { _, _ in clock.advance(seconds: 1); return book },
            healthEnabled: { true }, health: FakeHealthOutingReader(outings: [hike], recorder: nil),
            outingLedger: PhoneDiaryOutingLedger(rootOverride: root.appendingPathComponent("ledger")),
            submitOutings: { _, _, writeKey, outings in
                for outing in outings { await sent.record(writeKey, outing.id) }
                return DiaryOutingReceipt(recorded: outings.count, duplicates: 0, conflicts: [], newlyCompleted: [])
            },
            // The store looks at the clock as it takes the book, before it saves it and reads Health.
            now: {
                if clock.now > start {
                    MainActor.assumeIsolated {
                        settings.readKey = "ben-read"
                        settings.appWriteKey = "ben"
                    }
                }
                return clock.now
            })
        await store.refresh()
        #expect(settings.appWriteKey == "ben")
        #expect(await sent.all(named: "ben").isEmpty)
    }

    @Test("An outing the server has from someone else is left for them, and another server's players take none")
    func outingsAreLetGo() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let ledger = PhoneDiaryOutingLedger(rootOverride: root)
        let ann = "https://one.example.test#credential-ann", ben = "https://one.example.test#credential-ben"
        let ids = [Self.outingID(1), Self.outingID(2)]

        #expect(try await ledger.claim(ids, scope: ben) == Set(ids))
        #expect(try await ledger.claim(ids, scope: ann).isEmpty)
        #expect(try await ledger.claim(ids, scope: "https://two.example.test#credential-ann") == Set(ids))

        try await ledger.record(ids, refused: [ids[0]], scope: ben)
        #expect(try await ledger.claim(ids, scope: ben).isEmpty)
        #expect(try await ledger.claim(ids, scope: ann) == [ids[0]])
    }

    /// Review N3: an uploaded outing's tick should show this same visit —
    /// not only after the player backgrounds and reopens the app. The fake
    /// `fetchDiaries` answers differently on its second call (as the real
    /// server would once the outing is recorded), and a single `refresh()`
    /// must already reflect it.
    @Test("A successful Health upload refreshes the book immediately, not only on a later visit")
    func successfulUploadRefreshesBookImmediately() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let ledger = PhoneDiaryOutingLedger(rootOverride: root.appendingPathComponent("ledger"))
        let persistence = PhoneDiaryPersistence(rootOverride: root.appendingPathComponent("cache"))
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let beforeBook = Self.book(taskDone: false)
        let afterBook = Self.book(taskDone: true)
        let outing = DiaryOutingPayload(
            id: Self.outingID(3), kind: .hiking, startedAt: Date(timeIntervalSince1970: 100),
            endedAt: Date(timeIntervalSince1970: 2_000), durationSeconds: 1_900,
            distanceMetres: 8_000, ascentMetres: 350
        )
        let health = FakeHealthOutingReader(outings: [outing], recorder: nil)
        let fetchCount = CallCounter()
        let store = PhoneDiaryStore(
            settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in
                await fetchCount.increment() == 1 ? beforeBook : afterBook
            },
            healthEnabled: { true }, health: health, outingLedger: ledger,
            submitOutings: { _, _, _, outings in
                DiaryOutingReceipt(recorded: outings.count, duplicates: 0, conflicts: [], newlyCompleted: [])
            }
        )
        await store.refresh()
        #expect(await fetchCount.value() == 2)
        #expect(store.book == afterBook)
    }

    /// Review N2: the server refuses the whole submission the instant any
    /// one outing in it fails validation (`SQLiteDiaryStore.recordOutings`
    /// checks every outing before writing any), so a client that resent the
    /// same batch untouched would stall on that one workout forever. This
    /// drives the fake route to refuse any batch containing one specific
    /// id, exactly as a real "one bad outing" rejection would, and checks
    /// that the other two still get delivered this same visit, and that a
    /// second refresh does not retry the bad one or resend the good ones.
    @Test("A batch with one invalid workout still delivers the valid ones, and the next refresh moves on")
    func oneRefusedOutingDoesNotBlockTheRest() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let ledger = PhoneDiaryOutingLedger(rootOverride: root.appendingPathComponent("ledger"))
        let persistence = PhoneDiaryPersistence(rootOverride: root.appendingPathComponent("cache"))
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let onBook = Self.book(taskDone: true)

        func outing(_ index: Int) -> DiaryOutingPayload {
            DiaryOutingPayload(
                id: Self.outingID(index), kind: .hiking, startedAt: Date(timeIntervalSince1970: 100),
                endedAt: Date(timeIntervalSince1970: 2_000), durationSeconds: 1_900,
                distanceMetres: 8_000, ascentMetres: 350)
        }
        let good1 = outing(10)
        let refused = outing(11)
        let good2 = outing(12)
        let health = FakeHealthOutingReader(outings: [good1, refused, good2], recorder: nil)
        let submitRecorder = SubmittedOutingsRecorder()
        let store = PhoneDiaryStore(
            settings: settings, persistence: persistence, fetchDiaries: { _, _ in onBook },
            healthEnabled: { true }, health: health, outingLedger: ledger,
            submitOutings: { _, _, _, batch in
                if batch.contains(where: { $0.id == refused.id }) { throw SkillsAPIError.invalidRequest }
                await submitRecorder.record(batch)
                return DiaryOutingReceipt(recorded: batch.count, duplicates: 0, conflicts: [], newlyCompleted: [])
            }
        )
        await store.refresh()
        let delivered = Set(await submitRecorder.all().map(\.id))
        #expect(delivered == [good1.id, good2.id])

        let scope = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
        // Every outing the client saw this visit is now in the ledger: the
        // two delivered ones, and the refused one quarantined so it is
        // never retried.
        #expect(try await ledger.claim([good1.id, refused.id, good2.id], scope: scope).isEmpty)

        // A second refresh sees the same three Health outings again, but
        // nothing new is submitted: the good ones are already recorded and
        // the refused one is quarantined.
        await store.refresh()
        #expect(Set(await submitRecorder.all().map(\.id)) == [good1.id, good2.id])
    }

    /// Review finding 7: a strike refused because the server has already
    /// moved the task on (someone else struck or restored it since the
    /// phone's last read) used to show the same "couldn't reach the server"
    /// message as a dropped connection, and left the row on its old guess.
    /// It must say what actually happened, and refresh to the real state.
    @Test("A refused strike (task already changed on the server) shows why, and refreshes to the real state")
    func conflictedStrikeShowsItsOwnMessageAndRefreshes() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = PhoneDiaryPersistence(rootOverride: root)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let startingBook = Self.book(taskDone: true)
        // What the server actually has: another device already restored the
        // task before this swipe reached it.
        let realBook = Self.book(taskDone: false)
        let fetchCount = CallCounter()
        let store = PhoneDiaryStore(
            settings: settings, persistence: persistence, initialBook: startingBook,
            fetchDiaries: { _, _ in await fetchCount.increment(); return realBook },
            strike: { _, _, _, _ in throw SkillsAPIError.conflict }
        )
        await store.untick("t1")
        #expect(store.actionMessage == DiaryCopy.taskChangedMessage)
        #expect(await fetchCount.value() == 1)
        #expect(store.book == realBook)
    }

    /// Review finding 8: a `GET /diaries` refresh already in flight when a
    /// strike is made must not clobber that strike when the stale refresh
    /// resolves afterwards. The refresh is held open with `AsyncGate` until
    /// after the strike has already landed, so its answer is provably the
    /// older one.
    /// Review R2, PR #227: opening the Log tab's Lifts list or a lift
    /// record calls `refreshIfStale`, not `refresh`, so a live `GET
    /// /diaries` (a full judge pass inside a write transaction) does not
    /// fire on every repeat visit. This would fail if `refreshIfStale`
    /// called through to `refresh()` unconditionally: the second call
    /// would fetch again inside the cooldown, and `fetchCount` would read 2
    /// instead of 1.
    @Test("refreshIfStale skips the live fetch inside its cooldown, and fetches again once the cooldown has passed")
    func refreshIfStaleRespectsItsCooldown() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        let beforeBook = Self.book(taskDone: false)
        let afterBook = Self.book(taskDone: true)
        let fetchCount = CallCounter()
        let clock = Clock(Date(timeIntervalSince1970: 1_700_000_000))
        let store = PhoneDiaryStore(
            settings: settings,
            fetchDiaries: { _, _ in await fetchCount.increment() == 1 ? beforeBook : afterBook },
            now: { clock.now }
        )

        await store.refreshIfStale()
        #expect(await fetchCount.value() == 1)
        #expect(store.book == beforeBook)

        // 30 seconds later, well inside the 60-second default cooldown: the
        // cached book is kept as-is, with no live fetch.
        clock.advance(seconds: 30)
        await store.refreshIfStale()
        #expect(await fetchCount.value() == 1)
        #expect(store.book == beforeBook)

        // 31 seconds further on — 61 after the first attempt — the cooldown
        // has elapsed, so this visit does refresh live.
        clock.advance(seconds: 31)
        await store.refreshIfStale()
        #expect(await fetchCount.value() == 2)
        #expect(store.book == afterBook)
    }

    /// An explicit refresh (the same call Challenges' own Achievements tab
    /// makes) is never throttled by `refreshIfStale`'s cooldown, whichever
    /// one ran first.
    @Test("An explicit refresh() always fetches live, even seconds after refreshIfStale already did")
    func explicitRefreshIgnoresTheCooldown() async throws {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        let book = Self.book(taskDone: false)
        let fetchCount = CallCounter()
        let clock = Clock(Date(timeIntervalSince1970: 1_700_000_000))
        let store = PhoneDiaryStore(
            settings: settings, fetchDiaries: { _, _ in await fetchCount.increment(); return book },
            now: { clock.now }
        )

        await store.refreshIfStale()
        #expect(await fetchCount.value() == 1)

        clock.advance(seconds: 1)
        await store.refresh()
        #expect(await fetchCount.value() == 2)
    }

    @Test("A strike made while a refresh is in flight is not overwritten by that refresh's stale answer")
    func strikeDuringInFlightRefreshWinsOverStaleAnswer() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = PhoneDiaryPersistence(rootOverride: root)
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://diaries.example.test"
        settings.readKey = "read"
        settings.appWriteKey = "write"
        let staleBook = Self.book(taskDone: true)
        let struckBook = Self.book(taskDone: false)
        let gate = AsyncGate()
        let store = PhoneDiaryStore(
            settings: settings, persistence: persistence,
            fetchDiaries: { _, _ in await gate.waitThenReturn(staleBook) },
            strike: { _, _, _, _ in struckBook }
        )
        let refreshTask = Task { await store.refresh() }
        await gate.waitUntilFetchStarted()
        // The refresh is in flight and holds an older `generation`; the
        // strike below advances it, so the refresh's answer must be
        // dropped, not applied, once it resolves.
        await store.untick("t1")
        #expect(store.book?.diaries.first?.tiers.first?.tasks.first?.isComplete == false)
        await gate.release()
        await refreshTask.value
        #expect(store.book == struckBook)
    }
}

private struct FakeHealthOutingReader: DiaryOutingHealthReading {
    let outings: [DiaryOutingPayload]
    let recorder: OutingQueryRecorder?

    func outings(since: Date, until: Date) async throws -> [DiaryOutingPayload] {
        await recorder?.record(since: since, until: until)
        return outings
    }
}

/// Answers by date, as Health does.
private struct DatedHealthOutings: DiaryOutingHealthReading {
    let all: [DiaryOutingPayload]

    func outings(since: Date, until: Date) async throws -> [DiaryOutingPayload] {
        all.filter { $0.endedAt > since && $0.endedAt <= until }
    }
}

private actor OutingQueryRecorder {
    private(set) var wasQueried = false

    func record(since: Date, until: Date) {
        wasQueried = true
    }
}

/// Counts calls made from a `@Sendable` route closure and returns the count
/// after each increment, so a test can tell its first answer from its second
/// without a plain `var` a closure cannot mutate under strict concurrency.
private actor CallCounter {
    private var count = 0

    @discardableResult
    func increment() -> Int {
        count += 1
        return count
    }

    func value() -> Int { count }
}

private actor SubmittedOutingsRecorder {
    private var batches: [[DiaryOutingPayload]] = []

    func record(_ outings: [DiaryOutingPayload]) {
        batches.append(outings)
    }

    func all() -> [DiaryOutingPayload] {
        batches.flatMap { $0 }
    }
}

/// Records calls made from `@Sendable` route closures, which a plain `var`
/// captured by value cannot do under strict concurrency.
private actor CallRecorder {
    private var calls: [(name: String, taskID: String)] = []

    func record(_ name: String, _ taskID: String) { calls.append((name, taskID)) }

    func all(named name: String) -> [String] {
        calls.filter { $0.name == name }.map(\.taskID)
    }
}

/// Lets a test observe that a fetch has actually started (not merely been
/// scheduled) before asserting on the cached value it should not yet have
/// overwritten, then releases it to complete.
private actor AsyncGate {
    private var started: CheckedContinuation<Void, Never>?
    private var releaseContinuation: CheckedContinuation<Void, Never>?
    private var hasStarted = false

    func waitThenReturn(_ value: DiariesPayload) async -> DiariesPayload {
        hasStarted = true
        started?.resume(); started = nil
        await withCheckedContinuation { releaseContinuation = $0 }
        return value
    }

    func waitUntilFetchStarted() async {
        if hasStarted { return }
        await withCheckedContinuation { started = $0 }
    }

    func release() { releaseContinuation?.resume(); releaseContinuation = nil }
}

/// A wall clock the test moves, for `PhoneDiaryStore`'s injectable `now`
/// (the same pattern `CardioAwardStoreTests.Clock` uses).
private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant: Date
    init(_ instant: Date) { self.instant = instant }
    var now: Date {
        lock.lock(); defer { lock.unlock() }
        return instant
    }
    func advance(seconds: Double) {
        lock.lock(); defer { lock.unlock() }
        instant = instant.addingTimeInterval(seconds)
    }
}
