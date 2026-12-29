import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Phone Energy lifecycle")
@MainActor
struct PhoneEnergyLifecycleTests {
    @Test("The real phone store uploads to the isolated TLS QA server",
          .enabled(if: ProcessInfo.processInfo.environment["IRONROAD_TASK6_QA_URL"] != nil))
    func realPhoneStoreUploadsToQAServer() async throws {
        let environment = ProcessInfo.processInfo.environment
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = try #require(UserDefaults(suiteName: "task6-qa-" + UUID().uuidString))
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        settings.serverURLString = try #require(environment["IRONROAD_TASK6_QA_URL"])
        settings.readKey = try #require(environment["IRONROAD_TASK6_QA_READ_KEY"])
        settings.appWriteKey = try #require(environment["IRONROAD_TASK6_QA_WRITE_KEY"])
        let scope = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
        let persistence = RecoveryEnergyPersistence(rootOverride: directory)
        // Default SkillsAPIClient/URLSession, real server, and protected-file
        // persistence. The external QA receipt independently inspects its DB.
        let store = RecoveryEnergyStore(settings: settings, persistence: persistence)
        await store.start()
        #expect(!store.isRefreshing)
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        var acknowledged = false
        while !acknowledged && ContinuousClock.now < deadline {
            if case .loaded(let saved) = try await persistence.load(scope: scope) {
                acknowledged = saved.lastSnapshotUpload?.storeInstanceID == saved.storeInstanceID
                    && saved.lastSnapshotUpload?.revision == saved.revision
            }
            if !acknowledged { try await Task.sleep(for: .milliseconds(25)) }
        }
        #expect(acknowledged)
        #expect(store.errorMessage == nil)
        store.suspend()
    }

    @Test("A 404 records no upload and the next refresh retries; acknowledgement never changes Energy revision")
    func failedSnapshotRetriesAndSuccessPersists() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        await fixture.api.setUploadStatus(404)
        let store = fixture.store()
        await store.start()
        try await fixture.api.waitForUploads(1)
        for _ in 0..<100 { await Task.yield() }
        #expect(try await fixture.saved().lastSnapshotUpload == nil)
        await fixture.api.setUploadStatus(200)
        await store.refresh()
        try await fixture.waitForAcknowledgement(revision: store.deviceSnapshot.revision)
        #expect(await fixture.api.uploads.count == 2)
        let revision = store.deviceSnapshot.revision
        await store.refresh()
        #expect(store.deviceSnapshot.revision == revision)
        #expect(await fixture.api.uploads.count == 2)
    }

    @Test("Final capture includes debits and passive ticks that arrived across a suspended read")
    func coherentSnapshotAfterDelayedRead() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let anchor = fixture.clock.value
        var initial = RecoveryEnergyLocalDocument(activationAt: anchor)
        initial.events = [RecoveryEnergyWorkoutDebit(workoutID: "old", occurredAt: anchor,
            title: "Old", cost: 10, formulaVersion: 1).event]
        try await fixture.persistence.save(initial, scope: fixture.scope)
        fixture.clock.value = anchor.addingTimeInterval(10799)
        await fixture.api.holdRead()
        let store = fixture.store()
        let refresh = Task { await store.start() }
        try await fixture.api.waitForReadHold()
        fixture.clock.value = anchor.addingTimeInterval(10801)
        await fixture.api.setDebit(occurredAt: anchor.addingTimeInterval(10800), cost: 3)
        await fixture.api.releaseRead()
        await refresh.value
        try await fixture.waitForAcknowledgement(revision: store.deviceSnapshot.revision)
        let payload = try #require(await fixture.api.uploads.first)
        #expect(payload.asOf == anchor.addingTimeInterval(10801))
        #expect(payload.balance == 88) // 100 - 10 + one passive point - 3
        #expect(payload.workoutCursor == 1)
        #expect(payload.passiveAnchor == anchor)
    }

    @Test("After the server switches to rules v2 a hard workout puts Energy into debt and the snapshot says so")
    func rulesV2DebtReachesTheSnapshot() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let anchor = fixture.clock.value
        try await fixture.persistence.save(RecoveryEnergyLocalDocument(activationAt: anchor), scope: fixture.scope)
        fixture.clock.value = anchor.addingTimeInterval(3_600)
        let switchAt = anchor.addingTimeInterval(1_800)
        await fixture.api.setEpochs([.init(schemaVersion: 2, effectiveFrom: switchAt)])
        await fixture.api.setDebit(occurredAt: anchor.addingTimeInterval(2_700), cost: 130, formulaVersion: 2)
        let store = fixture.store()
        await store.start()
        try await fixture.waitForAcknowledgement(revision: store.deviceSnapshot.revision)
        #expect(store.balance == -25)
        #expect(store.band == .low)
        #expect((try? store.deviceSnapshot.validated()) != nil)
        let payload = try #require(await fixture.api.uploads.last)
        #expect(payload.energyRulesVersion == 2)
        #expect(payload.balance == -25)
        #expect(payload.passiveAnchor == switchAt)
        let saved = try await fixture.saved()
        #expect(saved.rulesSchedule == RecoveryEnergyRulesSchedule(epochs: [.init(schemaVersion: 2, effectiveFrom: switchAt)]))
    }

    @Test("Passive ticks saved under v1 after an unseen switch are withdrawn and replaced at the six-hour rate")
    func lateSwitchRematerialisesPassive() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let anchor = fixture.clock.value
        var initial = RecoveryEnergyLocalDocument(activationAt: anchor)
        initial.events = [RecoveryEnergyWorkoutDebit(workoutID: "old", occurredAt: anchor.addingTimeInterval(3_600),
            title: "Old", cost: 50, formulaVersion: 1).event]
        try await fixture.persistence.save(initial, scope: fixture.scope)
        fixture.clock.value = anchor.addingTimeInterval(10 * 3_600)
        let store = fixture.store()
        await store.start()
        #expect(store.balance == 53) // v1 ticks at 3, 6 and 9 hours
        await fixture.api.setEpochs([.init(schemaVersion: 2, effectiveFrom: anchor.addingTimeInterval(5 * 3_600))])
        fixture.clock.value = anchor.addingTimeInterval(11 * 3_600)
        await store.refresh()
        // The 6 h and 9 h v1 ticks fell after the switch; v2 ticks at 11 h.
        #expect(store.balance == 52)
        let passive = try await fixture.saved().events.filter { $0.kind == .passiveRest }
        #expect(passive.map(\.effectiveAt) == [3.0, 11.0].map { anchor.addingTimeInterval($0 * 3_600) })
        #expect(passive.last?.id.hasPrefix("passive:v2:") == true)
        #expect(passive.last?.detail == "Six hours elapsed")
    }

    @Test("A future-effective debit prevents a snapshot claiming those facts today")
    func futureFactsCannotUpload() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        await fixture.api.setDebit(occurredAt: fixture.clock.value.addingTimeInterval(60), cost: 3)
        let store = fixture.store()
        await store.start()
        for _ in 0..<100 { await Task.yield() }
        #expect(await fixture.api.uploads.isEmpty)
    }

    @Test("A held upload is independent, coalesces refreshes, and merges its receipt into the latest document")
    func heldUploadPreservesNewerFacts() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        await fixture.api.holdUpload()
        let store = fixture.store()
        await store.start()
        #expect(!store.isRefreshing)
        try await fixture.api.waitForUploads(1)
        await fixture.api.setDebit(occurredAt: fixture.clock.value, cost: 7)
        await store.refresh()
        await store.refresh()
        let newerRevision = store.deviceSnapshot.revision
        #expect(store.balance == 93)
        #expect(await fixture.api.uploads.count == 1)
        await fixture.api.releaseUpload()
        try await fixture.waitForAcknowledgement(revision: newerRevision)
        let saved = try await fixture.saved()
        #expect(saved.workoutCursor == 1)
        #expect(saved.revision == newerRevision)
        #expect(store.balance == 93)
        #expect(await fixture.api.uploads.count == 2)
    }

    @Test("Switching write/account identity while a PUT awaits cannot acknowledge the old capture")
    func switchedScopeRejectsStaleAcknowledgement() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        await fixture.api.holdUpload()
        let store = fixture.store()
        await store.start()
        try await fixture.api.waitForUploads(1)
        fixture.settings.readKey = "account-b"
        fixture.settings.appWriteKey = "write-b"
        await store.refresh()
        await fixture.api.releaseUpload()
        try await fixture.waitForAcknowledgement(revision: store.deviceSnapshot.revision)
        let prior = try await fixture.saved(scope: fixture.originalScope)
        #expect(prior.lastSnapshotUpload == nil)
        let latest = try await fixture.saved()
        #expect(latest.storeInstanceID != prior.storeInstanceID)
        #expect(latest.lastSnapshotUpload?.storeInstanceID == latest.storeInstanceID)
        #expect(await fixture.api.authorizations == ["write-a", "write-b"])
    }

    /// `save` starts the new account's saved figure again, which no test can
    /// do without the keychain, so this says the same.
    private func connect(_ fixture: EnergyUploadFixture, to account: String) {
        fixture.settings.publishRecoveryEnergySnapshot(.initial())
        fixture.settings.readKey = account
    }

    @Test("A second account opened on the same device never shows the first one's Energy")
    func theLastAccountsEnergyIsNotShown() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let store = fixture.store()
        await store.start()
        #expect(store.isKnown)
        await fixture.api.holdReading()
        connect(fixture, to: "account-b")
        let refresh = Task { await store.refresh() }
        try await fixture.api.waitForReadingHold()
        #expect(!store.isKnown)
        await fixture.api.releaseReading()
        await refresh.value
        #expect(store.isKnown)
        store.suspend()
    }

    @Test("A refresh still running when the account changes publishes nothing for the next one")
    func aLateRefreshPublishesNothing() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let store = fixture.store()
        await store.start()
        await fixture.api.holdReading()
        let refresh = Task { await store.refresh() }
        try await fixture.api.waitForReadingHold()
        connect(fixture, to: "account-b")
        await fixture.api.failReadings()
        await fixture.api.releaseReading()
        await refresh.value
        #expect(!store.isKnown)
        #expect(fixture.settings.recoveryEnergySnapshot.storeInstanceID == "uninitialised")
        store.suspend()
    }

    @Test("Changing just the write credential while a PUT awaits cannot acknowledge an old writer")
    func changedWriterRejectsStaleAcknowledgement() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        await fixture.api.holdUpload()
        let store = fixture.store()
        await store.start()
        try await fixture.api.waitForUploads(1)
        fixture.settings.appWriteKey = "write-b"
        await store.refresh()
        await fixture.api.releaseUpload()
        try await fixture.waitForAcknowledgement(revision: store.deviceSnapshot.revision)
        #expect(await fixture.api.authorizations == ["write-a", "write-b"])
    }

    @Test("A cancelled task cannot create an Energy ledger")
    func cancelledWorkCannotStartEnergy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = RecoveryEnergyStore(settings: .preview(),
            persistence: RecoveryEnergyPersistence(rootOverride: directory))
        let gate = ControlledWorkoutRead(())
        await gate.holdNext()
        let work = Task {
            _ = try? await gate.read()
            await store.start()
        }
        try await gate.waitForCalls(1)
        work.cancel()
        await gate.release(1)
        await work.value
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test("A retired Energy store cannot resume when its refresh policy permits work again")
    func retiredEnergyInstanceCannotRevive() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var permitsRefresh = false
        let store = RecoveryEnergyStore(settings: .preview(),
            persistence: RecoveryEnergyPersistence(rootOverride: directory),
            permitsRefresh: { permitsRefresh })
        await store.start()
        await store.refresh()
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        store.suspend()
        permitsRefresh = true
        await store.start()
        await store.refresh()
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test("A saved Sleep recovery setting reads back as on after relaunch, and Settings holds the toggle until then")
    func savedSleepSettingSurvivesRelaunch() async throws {
        let fixture = EnergyUploadFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var saved = RecoveryEnergyLocalDocument(activationAt: Date(timeIntervalSince1970: 1_800_000_000))
        saved.sleepRecoveryEnabled = true
        saved.sleepPresentationState = .enabledNoData
        try await fixture.persistence.save(saved, scope: fixture.scope)

        // A new store is what a relaunch after an app update builds.
        let store = fixture.store()
        #expect(!store.sleepSettingIsLoaded)
        #expect(!store.sleepRecoveryEnabled)
        await store.start()
        #expect(store.sleepSettingIsLoaded)
        #expect(store.sleepRecoveryEnabled)
        #expect(try await fixture.saved().sleepRecoveryEnabled)
    }

    @Test("When the saved file cannot be opened the toggle stays held instead of showing a false off")
    func unreadableSleepSettingKeepsToggleHeld() async throws {
        let fixture = EnergyUploadFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var saved = RecoveryEnergyLocalDocument(activationAt: Date(timeIntervalSince1970: 1_800_000_000))
        saved.sleepRecoveryEnabled = true
        try await fixture.persistence.save(saved, scope: fixture.scope)
        // A directory where the file should be makes the read throw, as a
        // protected file does before first unlock; it is not corrupt data.
        let url = fixture.directory.appendingPathComponent("Ironroad/RecoveryEnergy")
            .appendingPathComponent("energy-\(RecoveryEnergyPersistence.scopeToken(fixture.scope)).json")
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        let store = fixture.store()
        await store.start()
        #expect(!store.sleepSettingIsLoaded)
    }

    @Test("A missing or damaged Energy file restarts at 100 but keeps the player's Sleep recovery choice",
          arguments: [false, true])
    func lostFileKeepsTheSleepChoice(damaged: Bool) async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        fixture.recordSleepTap(true)
        if damaged {
            try await fixture.persistence.save(RecoveryEnergyLocalDocument(activationAt: fixture.clock.value),
                                               scope: fixture.scope)
            try Data("{".utf8).write(to: fixture.energyFile(scope: fixture.scope))
        }
        fixture.clock.value += 3_600

        let store = fixture.store()
        await store.start()
        #expect(store.sleepRecoveryEnabled)
        #expect(store.balance == 100)
        // As after a tap: nothing marks a place in Health's feed, so all sleep
        // since the restart is read, until a first night has arrived.
        let saved = try await fixture.saved()
        #expect(saved.sleepRecoveryEnabled)
        #expect(saved.activationAt == fixture.clock.value)
        #expect(saved.healthKitAnchor == nil)
        #expect(saved.sleepAuthoritativeReadPending == true)
        store.suspend()
    }

    /// The Energy folder is left out of backups; the saved choice is not.
    @Test("On a phone set up from a backup, where Health was never asked, sleep starts off and each night still counts")
    func restoredPhoneStillCountsNights() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        fixture.recordSleepTap(true)
        let first = fixture.clock.value // 15 Jan 2027, 08:00 UTC
        await fixture.api.setEpochs([.init(schemaVersion: 3, effectiveFrom: first.addingTimeInterval(-86_400))])
        let store = fixture.store(healthWasAsked: false)
        await store.start()
        #expect(!store.sleepRecoveryEnabled)
        #expect(fixture.sleepChoices == SleepRecoverySettingPolicy(choices: [fixture.scope: true]))

        await fixture.api.setDebit(occurredAt: first.addingTimeInterval(3_600), cost: 35)
        fixture.clock.value = first.addingTimeInterval(2 * 86_400)
        await store.refresh()
        #expect(try await fixture.saved().events.filter(\.isAssumedNight).count == 2)
        #expect(store.balance == 100)
        store.suspend()
    }

    @Test("A valid Energy file keeps its own sleep setting, and opening it saves no choice")
    func validFileBeatsTheSleepChoice() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        fixture.recordSleepTap(true)
        try await fixture.persistence.save(RecoveryEnergyLocalDocument(activationAt: fixture.clock.value),
                                           scope: fixture.scope)
        let store = fixture.store()
        await store.start()
        #expect(store.sleepSettingIsLoaded)
        #expect(!store.sleepRecoveryEnabled)
        #expect(fixture.sleepChoices == SleepRecoverySettingPolicy(choices: [fixture.scope: true]))
        store.suspend()
    }

    @Test("A launch that can't read its account leaves that account's sleep choice alone")
    func unconfiguredLaunchKeepsTheSleepChoice() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        fixture.recordSleepTap(true)
        let before = fixture.sleepChoices
        fixture.settings.readKey = ""
        let store = fixture.store()
        await store.start()
        #expect(store.sleepSettingIsLoaded)
        #expect(!store.sleepRecoveryEnabled)
        #expect(fixture.sleepChoices == before)

        fixture.settings.readKey = "account-a"
        await store.refresh()
        #expect(store.sleepRecoveryEnabled)
        store.suspend()
    }

    @Test("After the update an account's own file settles the old phone-wide value, even a false off")
    func oldPhoneWideValueIsSettledFromTheFile() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        fixture.defaults.set(false, forKey: SleepRecoverySettingPolicy.phoneWideKey)
        try await fixture.saveDocumentWithSleepOn()
        let store = fixture.store()
        await store.start()
        #expect(store.sleepRecoveryEnabled)
        #expect(fixture.sleepChoices == SleepRecoverySettingPolicy(choices: [fixture.scope: true]))
        store.suspend()
    }

    /// Nil is another account's file that can't be read, so it may be on.
    @Test("An old phone-wide on reaches an account with no file only when no other account's file may be on",
          arguments: [false, true, nil] as [Bool?])
    func oldPhoneWideOnNeedsNoOtherSource(otherIsOn: Bool?) async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        fixture.defaults.set(true, forKey: SleepRecoverySettingPolicy.phoneWideKey)
        var other = RecoveryEnergyLocalDocument(activationAt: fixture.clock.value)
        if otherIsOn == true { other.turnSleepRecoveryOn() }
        try await fixture.persistence.save(other, scope: "account-b")
        if otherIsOn == nil { try Data("{".utf8).write(to: fixture.energyFile(scope: "account-b")) }
        let store = fixture.store()
        await store.start()
        #expect(store.sleepRecoveryEnabled == (otherIsOn == false))
        #expect(fixture.sleepChoices.phoneWideValue == nil)
        store.suspend()
    }

    enum EnergyFilesLeft: CaseIterable { case nothing, onlyTheUnconfiguredProfile, itsOwnDamagedFile }

    /// A phone set up from a backup has no Energy folder, or, when its first
    /// launch had no connection, one holding only the unconfigured profile.
    @Test("An old phone-wide on is given to nobody once every account's Energy file has gone from the phone",
          arguments: EnergyFilesLeft.allCases)
    func oldPhoneWideOnNeedsAnAccountsFile(left: EnergyFilesLeft) async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        fixture.defaults.set(true, forKey: SleepRecoverySettingPolicy.phoneWideKey)
        let store = fixture.store()
        switch left {
        case .nothing: break
        case .onlyTheUnconfiguredProfile:
            fixture.settings.readKey = ""
            await store.start()
            #expect(fixture.sleepChoices.phoneWideValue == true)
            fixture.settings.readKey = "account-a"
        case .itsOwnDamagedFile:
            try await fixture.persistence.save(RecoveryEnergyLocalDocument(activationAt: fixture.clock.value),
                                               scope: fixture.scope)
            try Data("{".utf8).write(to: fixture.energyFile(scope: fixture.scope))
        }
        await store.start()
        let isTaken = left == .itsOwnDamagedFile
        #expect(store.sleepRecoveryEnabled == isTaken)
        #expect(fixture.sleepChoices == SleepRecoverySettingPolicy(choices: isTaken ? [fixture.scope: true] : [:]))
        store.suspend()
    }

    @Test("A sleep tap shows at once while it waits for a refresh, ignores a second tap, then is saved")
    func sleepTapWaitsForTheRefresh() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        try await fixture.saveDocumentWithSleepOn()
        await fixture.api.holdRead()
        let store = fixture.store()
        let refresh = Task { await store.start() }
        try await fixture.api.waitForReadHold()

        let save = try #require(store.setSleepRecoveryEnabled(false))
        #expect(store.sleepChangeIsPending)
        #expect(!store.sleepSwitchIsOn)
        #expect(store.sleepRecoveryEnabled)
        #expect(store.setSleepRecoveryEnabled(true) == nil)

        await fixture.api.releaseRead()
        await refresh.value
        await save.value
        #expect(!store.sleepChangeIsPending)
        #expect(!store.sleepSwitchIsOn)
        #expect(try await fixture.saved().sleepRecoveryEnabled == false)
        #expect(fixture.sleepChoices == SleepRecoverySettingPolicy(choices: [fixture.scope: false]))
        store.suspend()
    }

    @Test("A switch-on that Health allows but can't be saved goes back to off and says so")
    func failedSwitchOnSaysStillOff() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let store = fixture.store(requestSleepAccess: {})
        await store.start()
        try await fixture.waitForAcknowledgement(revision: store.deviceSnapshot.revision)
        let folder = fixture.energyFile(scope: fixture.scope).deletingLastPathComponent()
        try FileManager.default.removeItem(at: folder)
        try Data().write(to: folder)

        await store.setSleepRecoveryEnabled(true)?.value
        #expect(!store.sleepSwitchIsOn)
        #expect(store.errorMessage == SleepRecoveryCopy.notSaved(stillOn: false))
        #expect(fixture.sleepChoices == SleepRecoverySettingPolicy())
        store.suspend()
    }

    @Test("A damaged file on a phone Health never asked on starts again with sleep off; the choice is kept")
    func damagedFileOnARestoredPhone() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        fixture.recordSleepTap(true)
        try await fixture.persistence.save(RecoveryEnergyLocalDocument(activationAt: fixture.clock.value), scope: fixture.scope)
        try Data("{".utf8).write(to: fixture.energyFile(scope: fixture.scope))
        let store = fixture.store(healthWasAsked: false)
        await store.start()
        #expect(!store.sleepRecoveryEnabled)
        #expect(fixture.sleepChoices == SleepRecoverySettingPolicy(choices: [fixture.scope: true]))
        store.suspend()
    }

    @Test("A sleep tap that can't be saved returns the switch to the saved setting, says so, and saves no choice")
    func failedSleepSaveReturnsTheSwitch() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        try await fixture.saveDocumentWithSleepOn()
        let store = fixture.store()
        await store.start()
        // The upload's own save must be over before the folder is swapped.
        try await fixture.waitForAcknowledgement(revision: store.deviceSnapshot.revision)
        // A file where the Energy folder should be makes every save throw.
        let folder = fixture.energyFile(scope: fixture.scope).deletingLastPathComponent()
        try FileManager.default.removeItem(at: folder)
        try Data().write(to: folder)

        await store.setSleepRecoveryEnabled(false)?.value
        #expect(!store.sleepChangeIsPending)
        #expect(store.sleepSwitchIsOn)
        #expect(store.errorMessage == SleepRecoveryCopy.notSaved(stillOn: true))
        #expect(fixture.sleepChoices == SleepRecoverySettingPolicy())

        try FileManager.default.removeItem(at: folder)
        await store.setSleepRecoveryEnabled(false)?.value
        #expect(!store.sleepSwitchIsOn)
        #expect(store.errorMessage == nil)
        store.suspend()
    }

    @Test("A sleep tap still waiting when the account changes is not applied to the new account")
    func sleepTapStaysWithItsAccount() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        try await fixture.saveDocumentWithSleepOn()
        await fixture.api.holdRead()
        let store = fixture.store()
        let refresh = Task { await store.start() }
        try await fixture.api.waitForReadHold()

        let save = try #require(store.setSleepRecoveryEnabled(false))
        fixture.settings.readKey = "account-b"
        try await fixture.saveDocumentWithSleepOn()
        await fixture.api.releaseRead()
        await refresh.value
        await save.value
        #expect(store.sleepSwitchIsOn)
        #expect(try await fixture.saved().sleepRecoveryEnabled)
        #expect(try await fixture.saved(scope: fixture.originalScope).sleepRecoveryEnabled)
        #expect(fixture.sleepChoices == SleepRecoverySettingPolicy())
        store.suspend()
    }

    @Test("A saved document from before rules v3 decodes: the new fields are simply absent")
    func oldDocumentWithoutV3FieldsStillLoads() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        try await fixture.persistence.save(RecoveryEnergyLocalDocument(activationAt: fixture.clock.value),
                                           scope: fixture.scope)
        let url = fixture.directory.appendingPathComponent("Ironroad/RecoveryEnergy")
            .appendingPathComponent("energy-\(RecoveryEnergyPersistence.scopeToken(fixture.scope)).json")
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(!text.contains("costRevisionCursor") && !text.contains("standardNightsFrom") && !text.contains("serverServesCostRevisions"))
        guard case .loaded(let loaded) = try await fixture.persistence.load(scope: fixture.scope) else {
            Issue.record("A document without the v3 fields was quarantined")
            return
        }
        #expect(loaded.costRevisionCursor == nil && loaded.standardNightsFrom == nil)
    }

    @Test("A cost revision re-prices its workout once, advances the cursor, and is not re-applied on re-delivery")
    func costRevisionAppliedOnce() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let anchor = fixture.clock.value
        var initial = RecoveryEnergyLocalDocument(activationAt: anchor)
        initial.events = [RecoveryEnergyWorkoutDebit(workoutID: "w1", occurredAt: anchor.addingTimeInterval(60),
            title: "Day 2", cost: 50, formulaVersion: 1).event]
        try await fixture.persistence.save(initial, scope: fixture.scope)
        fixture.clock.value = anchor.addingTimeInterval(3_600)
        // "ghost" is a workout from before this ledger began: skipped, cursor still passes it.
        await fixture.api.setRevisions([
            .init(sequence: 5, workoutID: "w1", cost: 20, formulaVersion: 1),
            .init(sequence: 6, workoutID: "ghost", cost: 9, formulaVersion: 1)])
        let store = fixture.store()
        await store.start()
        try await fixture.waitForAcknowledgement(revision: store.deviceSnapshot.revision)
        #expect(store.balance == 80)
        let saved = try await fixture.saved()
        #expect(saved.costRevisionCursor == 6)
        let payload = try #require(await fixture.api.uploads.last)
        #expect(payload.costRevisionCursor == 6)
        #expect(payload.balance == 80)

        let revision = store.deviceSnapshot.revision
        await store.refresh()
        #expect(store.balance == 80)
        #expect(store.deviceSnapshot.revision == revision)
        #expect(await fixture.api.revisionRequests.last == 6)
    }

    @Test("Standard nights are credited only while sleep is off, once per local date, even across a time-zone change")
    func standardNightsMaterialise() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let anchor = fixture.clock.value // 15 Jan 2027, 08:00 UTC
        var initial = RecoveryEnergyLocalDocument(activationAt: anchor)
        initial.events = [RecoveryEnergyWorkoutDebit(workoutID: "w", occurredAt: anchor.addingTimeInterval(60),
            title: "Big day", cost: 35, formulaVersion: 1).event]
        try await fixture.persistence.save(initial, scope: fixture.scope)
        await fixture.api.setEpochs([.init(schemaVersion: 3, effectiveFrom: anchor.addingTimeInterval(120))])
        fixture.clock.value = anchor.addingTimeInterval(2 * 86_400 + 3_600) // 17 Jan 09:00 UTC
        let store = fixture.store()
        await store.start()
        func nightIDs() async throws -> [String] {
            try await fixture.saved().events.filter(\.isAssumedNight).map(\.id)
        }
        #expect(try await nightIDs() == ["sleep:assumed:2027-01-16", "sleep:assumed:2027-01-17"])
        try await fixture.api.waitForUploads(1)
        let payload = try #require(await fixture.api.uploads.last)
        #expect(payload.sleepSource == .assumed)
        #expect(payload.timeZoneIdentifier == TimeZone(identifier: "UTC")?.identifier)
        #expect(payload.energyRulesVersion == 3)
        store.suspend()

        // The phone lands in New York a day later. Its 07:00 on the 17th is a
        // different instant, but that date is already credited.
        fixture.clock.value = anchor.addingTimeInterval(3 * 86_400 + 5 * 3_600) // 18 Jan 13:00 UTC
        let travelling = fixture.store(timeZone: TimeZone(identifier: "America/New_York")!)
        await travelling.start()
        #expect(try await nightIDs() == ["sleep:assumed:2027-01-16", "sleep:assumed:2027-01-17",
                                         "sleep:assumed:2027-01-18"])
        travelling.suspend()
    }

    @Test("After a real night no standard one is credited until a read of Health finds one missing", arguments: [true, false])
    func noStandardNightsAfterARealOne(savedByThisVersion: Bool) async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let anchor = fixture.clock.value
        var initial = RecoveryEnergyLocalDocument(activationAt: anchor)
        initial.sleepRecoveryEnabled = true
        initial.sleepPresentationState = .enabledNoData
        if savedByThisVersion {
            initial.hasSeenRealNight = true
        } else { // An older version kept only the night itself.
            initial.events = [.init(id: SleepRecoveryReconciler.measuredNightIDPrefix + "1", kind: .sleep,
                effectiveAt: anchor.addingTimeInterval(60), requestedDelta: 20, title: "Sleep", detail: nil,
                sleepDurationSeconds: 28_800)]
        }
        try await fixture.persistence.save(initial, scope: fixture.scope)
        await fixture.api.setEpochs([.init(schemaVersion: 3, effectiveFrom: anchor.addingTimeInterval(120))])
        fixture.clock.value = anchor.addingTimeInterval(2 * 86_400 + 3_600)
        let store = fixture.store(readSleep: { _, _ in throw CocoaError(.fileReadNoPermission) })
        await store.start()
        try await fixture.api.waitForUploads(1)
        #expect(try await fixture.saved().events.filter(\.isAssumedNight).isEmpty)
        #expect(await fixture.api.uploads.last?.sleepSource == .measured)
        store.suspend()
    }

    /// A night of 7h 42m that ends at 06:42 UTC on 16 January, before which the player had trained, 35 Energy a time.
    private func morning(in fixture: EnergyUploadFixture, workouts: Int = 1) async throws -> (samples: [SleepRecoverySample], woke: Date) {
        let anchor = fixture.clock.value // 15 Jan 2027, 08:00 UTC
        var initial = RecoveryEnergyLocalDocument(activationAt: anchor)
        initial.turnSleepRecoveryOn()
        initial.hasSeenRealNight = true
        initial.events = (0..<workouts).map { index in
            RecoveryEnergyWorkoutDebit(workoutID: "w\(index)", occurredAt: anchor.addingTimeInterval(3_600 + Double(index) * 5 * 3_600),
                                       title: "Big day", cost: 35, formulaVersion: 1).event
        }
        try await fixture.persistence.save(initial, scope: fixture.scope)
        let asleep = anchor.addingTimeInterval(15 * 3_600)
        let woke = asleep.addingTimeInterval(7 * 3_600 + 42 * 60)
        return ([SleepRecoverySample(id: "night", start: asleep, end: woke, value: .asleep, stage: .core, sourceKey: "watch",
                                     isUserEntered: false, hasSleepStage: true, isAppleWatchSource: true)], woke)
    }

    @Test("A night is offered as the morning's moment once it is an hour old, and only once, even after a relaunch")
    func theMorningIsOfferedOnce() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let (samples, woke) = try await morning(in: fixture)
        let read: @MainActor (Data?, Date) async throws -> HealthKitSleepChanges = { _, _ in
            .init(addedSamples: samples, deletedSampleIDs: [], anchorData: Data([1]))
        }
        fixture.clock.value = woke.addingTimeInterval(59 * 60)
        let store = fixture.store(readSleep: read)
        await store.start()
        #expect(store.latestMaterialEntry?.kind == .sleep) // Counted at once, and shown later.
        #expect(store.morning == nil)
        let early = store.deviceSnapshot
        fixture.clock.value = woke.addingTimeInterval(61 * 60)
        await store.refresh()
        // The Watch gets one new copy, which says the night is whole, and no more.
        let settled = store.deviceSnapshot
        #expect(settled.canReplace(early) && settled.refreshedAt == fixture.clock.value)
        fixture.clock.value = woke.addingTimeInterval(62 * 60)
        await store.refresh()
        #expect(store.deviceSnapshot == settled)
        let moment = try #require(store.takeMorning())
        #expect(moment.slept == "7h 42m asleep")
        #expect(moment.balanceAfter - moment.balanceBefore == moment.restored)
        #expect(store.morning == nil)
        await store.refresh()
        #expect(store.morning == nil)
        store.suspend()

        let relaunched = fixture.store(readSleep: read)
        await relaunched.start()
        #expect(relaunched.morning == nil)
        relaunched.suspend()
    }

    @Test("A morning nobody recorded is offered as that, once, and the night still gets its own if it turns up late")
    func anUnrecordedMorning() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        // Two workouts, or the day between would fill the Energy and leave the short night nothing to give.
        let (samples, woke) = try await morning(in: fixture, workouts: 2)
        let late = woke.addingTimeInterval(23 * 3_600) // 05:42 the next morning, and in Health only by 10:30.
        let arrives = woke.addingTimeInterval(27.5 * 3_600)
        let clock = fixture.clock
        let store = fixture.store(readSleep: { _, _ in
            let second = SleepRecoverySample(id: "second", start: late.addingTimeInterval(-80 * 60), end: late, value: .asleep,
                                             stage: .core, sourceKey: "watch", isUserEntered: false, hasSleepStage: true,
                                             isAppleWatchSource: true)
            return .init(addedSamples: samples + (clock.value >= arrives ? [second] : []), deletedSampleIDs: [], anchorData: Data([1]))
        })
        clock.value = woke.addingTimeInterval(2 * 3_600)
        await store.start()
        #expect(store.takeMorning()?.kind == .restored)
        clock.value = woke.addingTimeInterval(14 * 3_600)
        await store.refresh()
        #expect(store.morning == nil)
        let evening = store.deviceSnapshot

        clock.value = woke.addingTimeInterval(27 * 3_600) // 09:42
        await store.refresh()
        #expect(store.deviceSnapshot.canReplace(evening)) // So that the Watch can say it too.
        let empty = try #require(store.takeMorning())
        #expect(empty.kind == .unrecorded && empty.given == 0 && empty.balanceBefore == empty.balanceAfter)
        await store.refresh()
        #expect(store.morning == nil)

        clock.value = arrives.addingTimeInterval(60)
        await store.refresh()
        let poor = try #require(store.takeMorning())
        #expect(poor.kind == .poor(usual: nil) && poor.slept == "1h 20m asleep" && poor.given == 4)
        store.suspend()
    }

    @Test("A morning found while the app was away is dropped if the player comes back in the evening")
    func aMorningIsNotShownAtNight() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let (samples, woke) = try await morning(in: fixture)
        fixture.clock.value = woke.addingTimeInterval(2 * 3_600)
        let store = fixture.store(readSleep: { _, _ in
            .init(addedSamples: samples, deletedSampleIDs: [], anchorData: Data([1]))
        })
        await store.start()
        #expect(store.morning != nil)
        fixture.clock.value = woke.addingTimeInterval(13 * 3_600)
        #expect(store.takeMorning() == nil)
        store.suspend()
    }

    @Test("Nothing is offered from the saved file alone: it may hold half a night")
    func anUnreadNightIsNotOffered() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let (samples, woke) = try await morning(in: fixture)
        let healthIsLocked = EnergyUploadClock() // Any later instant locks it.
        let opened = healthIsLocked.value
        fixture.clock.value = woke.addingTimeInterval(60)
        let store = fixture.store(readSleep: { _, _ in
            if healthIsLocked.value > opened { throw CocoaError(.fileReadNoPermission) }
            return .init(addedSamples: samples, deletedSampleIDs: [], anchorData: Data([1]))
        })
        await store.start()
        healthIsLocked.value = opened.addingTimeInterval(1)
        fixture.clock.value = woke.addingTimeInterval(2 * 3_600)
        await store.refresh()
        #expect(store.latestMaterialEntry?.kind == .sleep)
        #expect(store.morning == nil)
        store.suspend()
    }

    @Test("With Sleep recovery off the standard night is offered as soon as it counts")
    func aStandardNightIsOffered() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let anchor = fixture.clock.value // 15 Jan 2027, 08:00 UTC
        var initial = RecoveryEnergyLocalDocument(activationAt: anchor)
        initial.events = [RecoveryEnergyWorkoutDebit(workoutID: "w", occurredAt: anchor.addingTimeInterval(60),
            title: "Big day", cost: 35, formulaVersion: 1).event]
        try await fixture.persistence.save(initial, scope: fixture.scope)
        await fixture.api.setEpochs([.init(schemaVersion: 3, effectiveFrom: anchor.addingTimeInterval(120))])
        fixture.clock.value = anchor.addingTimeInterval(23 * 3_600 + 60) // 16 Jan 07:01 UTC
        let store = fixture.store()
        await store.start()
        let moment = try #require(store.morning)
        #expect(moment.isStandardNight && moment.slept == nil && moment.restored == 24)
        store.suspend()
    }

    @Test("Until the server serves cost revisions, readings keep the nine keys it accepts; then they add the v3 fields")
    func v3ReadingFieldsWaitForTheNewServer() async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let nine: Set<String> = ["schemaVersion", "snapshotID", "storeInstanceID", "ledgerRevision",
            "energyRulesVersion", "balance", "asOf", "workoutCursor", "passiveAnchor"]
        await fixture.api.setRevisionStatus(404)
        let store = fixture.store()
        await store.start()
        try await fixture.waitForAcknowledgement(revision: store.deviceSnapshot.revision)
        #expect(await fixture.api.uploadKeys == [nine])
        #expect(try await fixture.saved().serverServesCostRevisions == nil)
        #expect(store.errorMessage == nil)

        // The server is deployed: the feed answers, the fact is saved, and the
        // next reading states the sleep source, zone and cursor at once.
        await fixture.api.setRevisionStatus(200)
        await store.refresh()
        try await fixture.api.waitForUploads(2)
        #expect(await fixture.api.uploadKeys.last == nine.union(["sleepSource", "timeZoneIdentifier", "costRevisionCursor"]))
        #expect(try await fixture.saved().serverServesCostRevisions == true)
        let last = try #require(await fixture.api.uploads.last)
        #expect(last.sleepSource == .assumed)
        #expect(last.costRevisionCursor == 0)
        #expect(last.timeZoneIdentifier == TimeZone(identifier: "UTC")?.identifier)
        store.suspend()
    }

    /// The server issues each challenge under the rules in force at the
    /// workout's start. Under rules v3 that is 3, which the phone's own
    /// schedule agrees with, so it attests; a challenge naming v1 for the
    /// same workout (the server's old formula-derived answer) never is.
    @Test("A v3 workout's challenge is attested when it names rules v3, never when it names v1",
          arguments: [3, 1])
    func v3ChallengeAttests(issuedRulesVersion: Int) async throws {
        let fixture = EnergyUploadFixture()
        defer { fixture.close() }
        let anchor = fixture.clock.value // 15 Jan 2027, 08:00 UTC
        try await fixture.persistence.save(RecoveryEnergyLocalDocument(activationAt: anchor), scope: fixture.scope)
        await fixture.api.setEpochs([.init(schemaVersion: 3, effectiveFrom: anchor.addingTimeInterval(120))])
        await fixture.api.setDebit(occurredAt: anchor.addingTimeInterval(7_200), cost: 12)
        await fixture.api.setChallenges([RecoveryEnergyXPChallengePayload(
            workoutID: "new", challenge: UUID().uuidString.lowercased(), debitSequence: 1, requiredDebitCursor: 1,
            energyRulesVersion: issuedRulesVersion, startedAt: anchor.addingTimeInterval(5_400),
            deadlineAt: anchor.addingTimeInterval(86_400))])
        fixture.clock.value = anchor.addingTimeInterval(10_800)
        let store = fixture.store()
        await store.start()
        let saved = try await fixture.saved()
        #expect(saved.workoutCursor == 1)
        let finalisations = await fixture.api.finalisations
        if issuedRulesVersion == 3 {
            #expect(saved.xpAttestationOutboxByWorkoutID?["new"] != nil)
            #expect(finalisations.count == 1)
            #expect(finalisations.first?.energyRulesVersion == 3)
            #expect(finalisations.first?.evidenceStatus == "complete")
        } else {
            #expect(saved.xpAttestationOutboxByWorkoutID?["new"] == nil)
            #expect(finalisations.isEmpty)
        }
        store.suspend()
    }

    @Test("A permitted Energy store initializes its own ledger")
    func permittedStoreInitializesEnergy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = RecoveryEnergyStore(settings: .preview(),
            persistence: RecoveryEnergyPersistence(rootOverride: directory), permitsRefresh: { true })
        await store.start()
        #expect(FileManager.default.fileExists(atPath: directory.path))
    }
}

private final class EnergyUploadClock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant = Date(timeIntervalSince1970: 1_800_000_000)
    var value: Date {
        get { lock.withLock { instant } }
        set { lock.withLock { instant = newValue } }
    }
}

@MainActor
private struct EnergyUploadFixture {
    let settings: ConnectionSettings
    let defaults = UserDefaults(suiteName: "task6-energy-" + UUID().uuidString)!
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let clock = EnergyUploadClock()
    let api = EnergyUploadHTTP()
    let persistence: RecoveryEnergyPersistence
    let originalScope: String
    var scope: String { RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey) }
    var sleepChoices: SleepRecoverySettingPolicy { SleepRecoverySettingPolicy(defaults: defaults) }
    init() {
        settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        settings.serverURLString = "https://energy.invalid"
        settings.readKey = "account-a"
        settings.appWriteKey = "write-a"
        persistence = RecoveryEnergyPersistence(rootOverride: directory)
        originalScope = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
    }
    /// `healthWasAsked` stands in for iOS: a simulator has never asked for sleep.
    /// Without `requestSleepAccess`, switching sleep on asks iOS itself.
    func store(timeZone: TimeZone = TimeZone(identifier: "UTC")!, healthWasAsked: Bool = true,
               requestSleepAccess: (@MainActor () async throws -> Void)? = nil,
               readSleep: (@MainActor (Data?, Date) async throws -> HealthKitSleepChanges)? = nil) -> RecoveryEnergyStore {
        let api = api, clock = clock
        return RecoveryEnergyStore(settings: settings, persistence: persistence, now: { clock.value },
            apiTransport: { try await api.send($0) }, timeZone: { timeZone }, preferences: defaults,
            sleepAccessWasRequested: { healthWasAsked }, requestSleepAccess: requestSleepAccess, readSleep: readSleep)
    }
    func energyFile(scope: String) -> URL {
        directory.appendingPathComponent("Ironroad/RecoveryEnergy")
            .appendingPathComponent("energy-\(RecoveryEnergyPersistence.scopeToken(scope)).json")
    }
    func recordSleepTap(_ enabled: Bool) {
        SleepRecoverySettingPolicy.update(in: defaults) { $0.recordTap(enabled, scope: scope) }
    }
    func saveDocumentWithSleepOn() async throws {
        var document = RecoveryEnergyLocalDocument(activationAt: clock.value)
        document.turnSleepRecoveryOn()
        try await persistence.save(document, scope: scope)
    }
    func saved(scope override: String? = nil) async throws -> RecoveryEnergyLocalDocument {
        guard case .loaded(let document) = try await persistence.load(scope: override ?? scope) else {
            throw WorkoutReadTestError.timedOut
        }
        return document
    }
    func waitForAcknowledgement(revision: Int64) async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while try await saved().lastSnapshotUpload?.revision != revision {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
    func close() { try? FileManager.default.removeItem(at: directory) }
}

private actor EnergyUploadHTTP {
    private(set) var uploads: [RecoveryEnergySnapshotUploadPayload] = []
    private(set) var authorizations: [String] = []
    private var status = 200
    private var debit: RecoveryEnergyWorkoutDebitPayload?
    private var holdNextRead = false
    private var readHold: CheckedContinuation<Void, Never>?
    private var holdNextUpload = false
    private var uploadHold: CheckedContinuation<Void, Never>?
    func setUploadStatus(_ value: Int) { status = value }
    private var epochs: [RecoveryEnergyRulesEpoch]?
    func setDebit(occurredAt: Date, cost: Int, formulaVersion: Int = 1) {
        debit = .init(sequence: 1, workoutID: "new", occurredAt: occurredAt, title: "New", cost: cost,
                      formulaVersion: formulaVersion)
    }
    func setEpochs(_ value: [RecoveryEnergyRulesEpoch]?) { epochs = value }
    private var revisionRows: [RecoveryEnergyWorkoutCostRevisionPayload] = []
    private(set) var revisionRequests: [Int64] = []
    func setRevisions(_ rows: [RecoveryEnergyWorkoutCostRevisionPayload]) { revisionRows = rows }
    /// 404 is what the production server before rules v3 answers.
    private var revisionStatus = 200
    func setRevisionStatus(_ value: Int) { revisionStatus = value }
    /// The top-level keys of each uploaded reading, as the server sees them.
    private(set) var uploadKeys: [Set<String>] = []
    private var challenges: [RecoveryEnergyXPChallengePayload] = []
    func setChallenges(_ value: [RecoveryEnergyXPChallengePayload]) { challenges = value }
    /// Each attestation body the phone PUT, answered 503 so it stays queued.
    struct Finalisation: Sendable { let energyRulesVersion: Int?; let evidenceStatus: String? }
    private(set) var finalisations: [Finalisation] = []
    func holdRead() { holdNextRead = true }
    func releaseRead() { readHold?.resume(); readHold = nil }
    private var holdNextReading = false
    private var readingHold: CheckedContinuation<Void, Never>?
    private var readingStatus = 200
    func holdReading() { holdNextReading = true }
    func releaseReading() { readingHold?.resume(); readingHold = nil }
    func failReadings() { readingStatus = 503 }
    func waitForReadingHold() async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while readingHold == nil {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
    func holdUpload() { holdNextUpload = true }
    func releaseUpload() { uploadHold?.resume(); uploadHold = nil }
    func waitForReadHold() async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while readHold == nil {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
    func waitForUploads(_ count: Int) async throws {
        let deadline = ContinuousClock.now + workoutTestWaitLimit
        while uploads.count < count || (holdNextUpload && uploadHold == nil) {
            guard ContinuousClock.now < deadline else { throw WorkoutReadTestError.timedOut }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try #require(request.url)
        if url.path.contains("/snapshots/") {
            #expect(request.httpMethod == "PUT")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            let payload = try APIJSONCoding.decode(RecoveryEnergySnapshotUploadPayload.self,
                from: #require(request.httpBody))
            #expect(url.lastPathComponent == payload.snapshotID)
            uploads.append(payload)
            let object = try JSONSerialization.jsonObject(with: #require(request.httpBody)) as? [String: Any]
            uploadKeys.append(Set(object?.keys.map { $0 } ?? []))
            authorizations.append(request.value(forHTTPHeaderField: "Authorization") ?? "")
            let responseStatus = status
            if holdNextUpload {
                holdNextUpload = false
                await withCheckedContinuation { uploadHold = $0 }
            }
            let receipt = RecoveryEnergySnapshotReceiptPayload(snapshotID: payload.snapshotID,
                disposition: .stored, receivedAt: payload.asOf)
            return (try APIJSONCoding.encode(receipt), HTTPURLResponse(url: url, statusCode: responseStatus,
                httpVersion: nil, headerFields: nil)!)
        }
        if url.path.hasSuffix("energy/reading") {
            let answers = readingStatus
            if holdNextReading {
                holdNextReading = false
                await withCheckedContinuation { readingHold = $0 }
            }
            guard answers == 200 else {
                return (Data(), HTTPURLResponse(url: url, statusCode: answers, httpVersion: nil, headerFields: nil)!)
            }
            // No other device has ever kept this account's Energy.
            return (try APIJSONCoding.encode(RecoveryEnergyReadingPayload(keeper: nil, reading: nil)),
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        if url.path.hasSuffix("xp-challenges") {
            return (try JSONEncoder().encode(RecoveryEnergyXPChallengeListPayload(challenges: challenges)),
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        if url.path.hasSuffix("xp-finalisation") {
            #expect(request.httpMethod == "PUT")
            let body = try JSONSerialization.jsonObject(with: #require(request.httpBody)) as? [String: Any] ?? [:]
            finalisations.append(.init(energyRulesVersion: body["energyRulesVersion"] as? Int,
                                       evidenceStatus: body["evidenceStatus"] as? String))
            return (Data(), HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil)!)
        }
        if url.path.hasSuffix("workout-cost-revisions") {
            guard revisionStatus == 200 else {
                return (Data(), HTTPURLResponse(url: url, statusCode: revisionStatus, httpVersion: nil, headerFields: nil)!)
            }
            let cursor = Int64(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .first(where: { $0.name == "after" })?.value ?? "0") ?? 0
            revisionRequests.append(cursor)
            let rows = revisionRows.filter { $0.sequence > cursor }
            return (try JSONEncoder().encode(RecoveryEnergyWorkoutCostRevisionPagePayload(revisions: rows,
                nextCursor: rows.last?.sequence ?? cursor, hasMore: false)), HTTPURLResponse(url: url,
                statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        if url.path.hasSuffix("workout-debits") {
            if holdNextRead {
                holdNextRead = false
                await withCheckedContinuation { readHold = $0 }
            }
            let cursor = Int64(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .first(where: { $0.name == "after" })?.value ?? "0") ?? 0
            let rows = debit.map { $0.sequence > cursor ? [$0] : [] } ?? []
            return (try JSONEncoder().encode(RecoveryEnergyWorkoutDebitPagePayload(debits: rows,
                nextCursor: rows.last?.sequence ?? cursor, hasMore: false, energyRulesEpochs: epochs)), HTTPURLResponse(url: url,
                statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        return (Data("{\"schemaVersion\":1,\"challenges\":[]}".utf8), HTTPURLResponse(url: url,
            statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
