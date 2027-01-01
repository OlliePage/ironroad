#if DEBUG
import IronroadCore
import SwiftUI

/// Settings with everything switched on and answered, for photographs and
/// screen tests: `--ironroad-open=settings/<page>/sample`. Memory and a
/// temporary folder only. Nothing reaches Apple Health, the keychain, the
/// player's own preferences or a server.
@MainActor
final class PadSettingsSamples {
    private let settings: ConnectionSettings = {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://settings-sample.invalid"
        settings.readKey = "settings-sample-read"
        settings.appWriteKey = "settings-sample-write"
        return settings
    }()
    private let health = SampleHealth()
    private let notifications = PhoneNotificationRetryFixture()
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("SettingsSample-" + UUID().uuidString, isDirectory: true)
    private let moment = Date().addingTimeInterval(-3 * 3_600)

    private let bodyMass: PhoneBodyMassStore
    private let weighIns: BodyMassHealthSyncStore
    private let cardio: CardioAwardStore
    private let prayer: PrayerAwardStore
    private let decay: PhoneDecayPauseStore
    private let fading: PhoneFadingSpeedStore
    private let hevy: PhoneHevySwitchStore
    private let hevyConnection: PhoneHevyConnectionStore
    private let sleep: RecoveryEnergyStore
    private let sync: PhoneWorkoutSyncStatusViewModel
    private var hasStarted = false

    /// `hasHevy` is false for a picture of the page that asks for a key.
    init(hasHevy: Bool) {
        let moment = moment
        let server = SampleServer(moment: moment, hasHevy: hasHevy)
        bodyMass = PhoneBodyMassStore(settings: settings, cache: .bodyMass(rootURL: folder),
                                      persistence: SampleIntents(), clientProvider: { server })
        weighIns = BodyMassHealthSyncStore(settings: settings, persistence: .init(rootOverride: folder), healthKit: health,
                                           submitReading: { _, _, _, _ in throw SampleServer.Closed() })
        cardio = CardioAwardStore(settings: settings, persistence: .init(rootOverride: folder), healthKit: health,
                                  readBodyMass: { _, _ in 82.4 },
                                  submitAward: { _, _, _, _ in throw SampleServer.Closed() },
                                  submitHealthActivity: { _, _, _, _ in throw SampleServer.Closed() })
        prayer = PrayerAwardStore(settings: settings, persistence: .init(rootOverride: folder), healthKit: health,
                                  readSleepIntervals: { _ in [] },
                                  submitAward: { _, _, _, _ in throw SampleServer.Closed() })
        decay = PhoneDecayPauseStore(settings: settings, cache: .decayPause(rootURL: folder), clientProvider: { server })
        fading = PhoneFadingSpeedStore(settings: settings, cache: .fadingSpeed(rootURL: folder), clientProvider: { server })
        hevy = PhoneHevySwitchStore(settings: settings, cache: .workoutSources(rootURL: folder), clientProvider: { server })
        hevyConnection = PhoneHevyConnectionStore(settings: settings, clientProvider: { server })
        sleep = .preview(snapshot: RecoveryEnergyPreviewFixtures.moonRestoration)
        sync = PhoneWorkoutSyncStatusViewModel(settings: settings, cache: .syncStatus(rootURL: folder), request: { _, _ in
            WorkoutSyncPayload(configured: true, connectedAt: moment.addingTimeInterval(-90 * 86_400),
                               bootstrapCompletedAt: moment.addingTimeInterval(-90 * 86_400),
                               lastSourceContactAt: moment, lastCompletedSourceCheckAt: moment,
                               lastSuccessfulImportAt: moment.addingTimeInterval(-26 * 3_600))
        })
    }

    func screen(in screen: SettingsScreen, form: SettingsForm) -> SettingsScreen {
        SettingsScreen(settings: screen.settings, energyStore: sleep, notifications: notifications.coordinator,
                       bodyMassStore: bodyMass, bodyMassHealthSyncStore: weighIns, skillModel: screen.skillModel,
                       syncStatus: sync, refreshWorkoutProgress: { [bodyMass, sync] in
                           await bodyMass.refresh()
                           await sync.refresh()
                       },
                       onClose: {}, onConnected: screen.onConnected, form: form, cardioStore: cardio, prayerStore: prayer,
                       decayPauseStore: decay, fadingSpeedStore: fading, lockScreenPanel: screen.lockScreenPanel,
                       hevySwitch: hevy, hevyConnection: hevyConnection,
                       workoutHistory: screen.workoutHistory, friends: screen.friends, wiki: screen.wiki)
    }

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        do { try await saveDocuments() } catch { assertionFailure("The sample could not be kept: \(error)") }
        bodyMass.setActive(true)
        decay.setActive(true)
        await notifications.start()
        await notifications.coordinator.loadPreferences()
        await bodyMass.refresh()
        await sync.refresh()
        await decay.refresh()
        await fading.refresh()
        await hevy.refresh()
        await weighIns.start()
        await cardio.start()
        await prayer.start()
    }

    /// What each store finds as if it had been switched on some weeks ago.
    private func saveDocuments() async throws {
        let scope = settings.accountScope
        let started = moment.addingTimeInterval(-20 * 86_400)
        var weighing = BodyMassHealthSyncLocalDocument(activationAt: started)
        weighing.enabled = true
        weighing.presentationState = .active
        weighing.recordedCount = 12
        weighing.lastRecordedReadingID = "mass-" + UUID().uuidString.lowercased()
        weighing.lastRecordedKilograms = 82.1
        weighing.lastRecordedAt = moment
        try await BodyMassHealthSyncPersistence(rootOverride: folder).save(weighing, scope: scope)

        var heart = CardioAwardLocalDocument(activationAt: started)
        heart.enabled = true
        heart.presentationState = .active
        heart.maximumHeartRate = 187
        heart.maximumHeartRateSource = .recordedWorkouts
        heart.maximumHeartRateReadAt = Date()
        heart.restingHeartRate = 54
        heart.restingHeartRateSource = .health
        heart.restingHeartRateReadAt = Date()
        heart.bodyMassKilograms = 82.4
        heart.bodyMassReadAt = Date()
        heart.recordedAwardCount = 9
        heart.lastRecordedAward = .init(awardID: "sample", skill: .endurance, xp: 1_240, occurredAt: moment,
                                        recordedAt: moment, duplicate: false, points: 62, scoredMinutes: 41,
                                        medianIntensityPercent: 68, maximumHeartRate: 187, intensityBasis: .reserve,
                                        restingHeartRate: 54)
        try await CardioAwardPersistence(rootOverride: folder).save(heart, scope: scope)

        var mindful = PrayerAwardLocalDocument(activationAt: started)
        mindful.enabled = true
        mindful.lastAward = .init(awardID: "sample", xp: 600, occurredAt: moment, recordedAt: moment, duplicate: false,
                                  sessionMinutes: 10, creditedMinutes: 10, dayKey: "2026-10-07")
        try await PrayerAwardPersistence(rootOverride: folder).save(mindful, scope: scope)
    }
}

/// Apple Health with nothing new in it.
@MainActor
private final class SampleHealth: CardioHealthReading, MindfulHealthReading, BodyMassHealthReading {
    let isHealthDataAvailable = true
    var changeHandler: (() async -> Void)?
    func requestReadAuthorization() async throws {}
    func startObserving() async {}
    func stopObserving() async {}
    func workoutChanges(after anchorData: Data?, since activationAt: Date) async throws -> HealthKitWorkoutChanges {
        .init(addedWorkouts: [], deletedWorkoutIDs: [], anchorData: anchorData)
    }
    func workouts(ids: Set<String>) async throws -> [RecordedCardioWorkout] { [] }
    func maximumHeartRate(inYearEnding end: Date) async throws -> Double? { 187 }
    func ageInYears(at date: Date) throws -> Double? { nil }
    func restingHeartRate(inDaysEnding end: Date, days: Int) async throws -> Double? { 54 }
    func changes(after anchorData: Data?, since activationAt: Date) async throws -> HealthKitMindfulChanges {
        .init(added: [], deletedSampleIDs: [], anchorData: anchorData)
    }
    func changes(after anchorData: Data?, since activationAt: Date) async throws -> HealthKitBodyMassChanges {
        .init(addedSamples: [], deletedSampleIDs: [], anchorData: anchorData)
    }
}

private actor SampleServer: BodyMassAPI, DecayPauseAPI, FadingSpeedAPI, WorkoutSourcesAPI, HevyConnectionAPI {
    struct Closed: Error {}
    let moment: Date
    private var pausedAt: Date?
    private var fadingSpeed = SkillDecay.Speed.initial
    private var hevy = WorkoutSourcesPayload.Hevy(isOn: true, changedAt: nil)
    private var hevyKey: HevyConnectionPayload

    init(moment: Date, hasHevy: Bool) {
        self.moment = moment
        hevyKey = hasHevy ? .init(state: .connected, connectedAt: moment.addingTimeInterval(-90 * 86_400)) : .init(state: .notConnected)
        pausedAt = moment.addingTimeInterval(-2 * 86_400)
    }

    func state() async throws -> BodyMassStatePayload {
        .init(asOf: Date(), averageKilograms: 82.4,
              latest: .init(readingID: "mass-" + UUID().uuidString.lowercased(), kilograms: 82.1, measuredAt: moment, source: .healthKit),
              source: .measured)
    }
    func record(_ reading: PreparedBodyMassReading) async throws -> BodyMassReceiptPayload { throw Closed() }

    func speed() async throws -> DecaySpeedPayload { .init(speed: fadingSpeed, startsAt: moment) }
    func choose(_ speed: SkillDecay.Speed) async throws -> DecaySpeedPayload {
        fadingSpeed = speed
        return .init(speed: speed, startsAt: Date())
    }

    func workoutSources() async throws -> WorkoutSourcesPayload { .init(hevy: hevy) }
    func setHevy(isOn: Bool) async throws -> WorkoutSourcesPayload {
        hevy = .init(isOn: isOn, changedAt: Date())
        return .init(hevy: hevy)
    }

    func hevyConnection() async throws -> HevyConnectionPayload { hevyKey }
    func connectHevy(key: String) async throws -> HevyConnectionPayload {
        hevyKey = .init(state: .connected, connectedAt: Date())
        return hevyKey
    }
    func disconnectHevy() async throws -> HevyConnectionPayload {
        hevyKey = .init(state: .notConnected)
        return hevyKey
    }

    func state() async throws -> DecayPauseStatePayload { pause }
    func start() async throws -> DecayPauseStatePayload { pausedAt = Date(); return pause }
    func end() async throws -> DecayPauseStatePayload { pausedAt = nil; return pause }
    private var pause: DecayPauseStatePayload {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = Date()
        return .init(active: pausedAt.map {
            .init(pauseID: "sample", startedAt: $0, endsByAllowanceAt: now.addingTimeInterval(26 * 86_400))
        }, year: calendar.component(.year, from: now), asOf: now, allowanceSeconds: 28 * 86_400,
              remainingSeconds: 26 * 86_400, pausesThisYear: [])
    }
}

@MainActor
private final class SampleIntents: PhoneBodyMassIntentPersisting {
    private var kept: PreparedBodyMassReading?
    func load(scope: String) throws -> PreparedBodyMassReading? { kept }
    func save(_ reading: PreparedBodyMassReading, scope: String) throws { kept = reading }
    func remove(_ reading: PreparedBodyMassReading, scope: String) throws { kept = nil }
}
#endif
