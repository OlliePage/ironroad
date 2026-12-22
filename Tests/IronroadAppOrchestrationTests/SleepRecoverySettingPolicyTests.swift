import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Sleep recovery setting")
struct SleepRecoverySettingPolicyTests {
    private typealias Policy = SleepRecoverySettingPolicy

    /// The keys on players' phones. Neither may ever be renamed.
    private let phoneWideKey = "ironroad.sleepRecoveryEnabled"
    private let choicesKey = "ironroad.sleepRecoveryChoices.v1"

    private let home = RecoveryEnergyScopeIdentity.make(
        baseURL: URL(string: "https://fitness.example"), readKey: "first-key")
    private let other = RecoveryEnergyScopeIdentity.make(
        baseURL: URL(string: "https://fitness.example"), readKey: "second-key")
    private let unconfigured = RecoveryEnergyScopeIdentity.make(baseURL: nil, readKey: "first-key")

    /// What the phone does each time an account's Energy opens. `inFile` is nil
    /// when the file is missing or damaged and a new one starts at 100 Energy.
    private func open(_ scope: String, inFile: Bool?, anotherFileMayBeOn: Bool = false,
                      in defaults: UserDefaults) -> Bool {
        Policy.update(in: defaults) {
            $0.open(inFile: inFile, scope: scope, anotherFileMayBeOn: anotherFileMayBeOn)
        }
    }

    // MARK: Opening an account

    @Test("When its Energy file is lost an account starts from its last tap, and off when there was none")
    func lostFileKeepsTheLastTap() {
        var policy = Policy()
        #expect(policy.open(inFile: nil, scope: home, anotherFileMayBeOn: false) == false)
        policy.recordTap(true, scope: home)
        #expect(policy.open(inFile: nil, scope: home, anotherFileMayBeOn: false) == true)
        policy.recordTap(false, scope: home)
        #expect(policy.open(inFile: nil, scope: home, anotherFileMayBeOn: false) == false)
    }

    @Test("A new file starts with sleep on only if iOS has asked for Health on this phone; the choice is kept either way",
          arguments: [true, false])
    func newFileNeedsHealthToHaveBeenAsked(healthWasAsked: Bool) {
        // The player's own last tap, then the value an earlier build left.
        for saved in [Policy(choices: [home: true]), Policy(phoneWideValue: true)] {
            var policy = saved
            #expect(policy.open(inFile: nil, scope: home, anotherFileMayBeOn: false,
                                healthWasAsked: healthWasAsked) == healthWasAsked)
            #expect(policy == Policy(choices: [home: true]))
            for inFile in [true, false] {
                #expect(policy.open(inFile: inFile, scope: home, anotherFileMayBeOn: false,
                                    healthWasAsked: healthWasAsked) == inFile)
            }
        }
    }

    @Test("A valid Energy file always wins over the saved choice", arguments: [true, false], [true, false])
    func validFileWins(inFile: Bool, tapped: Bool) {
        var policy = Policy()
        policy.recordTap(tapped, scope: home)
        #expect(policy.open(inFile: inFile, scope: home, anotherFileMayBeOn: false) == inFile)
        #expect(policy.choices == [home: tapped])
    }

    @Test("Opening an account never writes a preference; only a tap does")
    func openingWritesNothing() throws {
        let defaults = MemoryDefaults()
        for inFile in [nil, false, true] {
            _ = open(home, inFile: inFile, in: defaults)
            #expect(defaults.object(forKey: choicesKey) == nil)
            #expect(defaults.object(forKey: phoneWideKey) == nil)
        }
        Policy.update(in: defaults) { $0.recordTap(true, scope: home) }
        let saved = try #require(defaults.data(forKey: choicesKey))
        for inFile in [nil, false, true] {
            _ = open(home, inFile: inFile, in: defaults)
            _ = open(other, inFile: inFile, in: defaults)
            #expect(defaults.data(forKey: choicesKey) == saved)
        }
        #expect(defaults.object(forKey: phoneWideKey) == nil)
    }

    @Test("One account's choice never reaches another")
    func choicesStayWithTheirAccount() {
        let defaults = MemoryDefaults()
        Policy.update(in: defaults) { $0.recordTap(true, scope: home) }
        #expect(!open(other, inFile: nil, in: defaults))
        Policy.update(in: defaults) { $0.recordTap(false, scope: other) }
        #expect(open(home, inFile: nil, in: defaults))
        #expect(!open(other, inFile: nil, in: defaults))
    }

    @Test("A launch that can't read its account saves, uses and clears nobody's choice")
    func unconfiguredTouchesNothing() {
        let defaults = MemoryDefaults()
        Policy.update(in: defaults) { $0.recordTap(true, scope: home) }
        defaults.set(true, forKey: phoneWideKey)
        let before = Policy(defaults: defaults)

        #expect(!open(unconfigured, inFile: nil, in: defaults))
        #expect(!open(unconfigured, inFile: false, in: defaults))
        Policy.update(in: defaults) { $0.recordTap(false, scope: unconfigured) }
        #expect(Policy(defaults: defaults) == before)
        #expect(open(home, inFile: nil, in: defaults))

        // Its own valid file still keeps its own setting.
        #expect(open(unconfigured, inFile: true, in: defaults))
        #expect(!open(unconfigured, inFile: nil, in: defaults))
    }

    // MARK: The one value earlier builds kept for the whole phone

    @Test("The first account to open settles the old value once, and it is then deleted")
    func oldValueIsUsedOnce() {
        let defaults = MemoryDefaults()
        defaults.set(true, forKey: phoneWideKey)
        #expect(open(home, inFile: nil, in: defaults))
        #expect(defaults.object(forKey: phoneWideKey) == nil)
        #expect(!open(other, inFile: nil, in: defaults))
        #expect(open(home, inFile: nil, in: defaults))
        #expect(Policy(defaults: defaults).choices == [home: true])
    }

    @Test("A valid file beats the old value, and its own setting is what survives a later loss",
          arguments: [true, false], [true, false])
    func validFileBeatsTheOldValue(inFile: Bool, old: Bool) {
        var policy = Policy(phoneWideValue: old)
        #expect(policy.open(inFile: inFile, scope: home, anotherFileMayBeOn: true) == inFile)
        #expect(policy == Policy(choices: [home: inFile]))
        #expect(policy.open(inFile: nil, scope: home, anotherFileMayBeOn: true) == inFile)
    }

    @Test("With the file lost, an old on is taken only when no other Energy file can have written it",
          arguments: [true, false])
    func oldOnNeedsNoOtherSource(anotherFileMayBeOn: Bool) {
        var policy = Policy(phoneWideValue: true)
        #expect(policy.open(inFile: nil, scope: home, anotherFileMayBeOn: anotherFileMayBeOn) == !anotherFileMayBeOn)
        #expect(policy == Policy(choices: anotherFileMayBeOn ? [:] : [home: true]))
    }

    @Test("With the file lost, an old off is dropped: the lost-file bug may have written it")
    func oldOffIsNeverAChoice() {
        var policy = Policy(phoneWideValue: false)
        #expect(policy.open(inFile: nil, scope: home, anotherFileMayBeOn: false) == false)
        #expect(policy == Policy())
    }

    @Test("A choice already saved for the account beats an old value that an older build put back")
    func savedChoiceBeatsTheOldValue() {
        var policy = Policy(choices: [home: false], phoneWideValue: true)
        #expect(policy.open(inFile: nil, scope: home, anotherFileMayBeOn: false) == false)
        #expect(policy == Policy(choices: [home: false]))
    }

    // MARK: Storage

    @Test("Choices survive a relaunch, and a record that can't be read counts as no choice")
    func storage() {
        let defaults = MemoryDefaults()
        Policy.update(in: defaults) { $0.recordTap(true, scope: home) }
        Policy.update(in: defaults) { $0.recordTap(false, scope: other) }
        #expect(Policy(defaults: defaults) == Policy(choices: [home: true, other: false]))

        defaults.set(Data("{".utf8), forKey: choicesKey)
        #expect(Policy(defaults: defaults) == Policy())
        #expect(!open(home, inFile: nil, in: defaults))
    }

    @Test("Before any account opens, a launch listens for sleep if any account has it on")
    func launchBeforeAnyAccountOpens() {
        #expect(!Policy().isOnForAnyAccount)
        #expect(!Policy(choices: [home: false], phoneWideValue: false).isOnForAnyAccount)
        #expect(Policy(choices: [home: false, other: true]).isOnForAnyAccount)
        #expect(Policy(phoneWideValue: true).isOnForAnyAccount)
    }

    // MARK: The switch while a tap is being saved

    @Test("While a tap is being saved the switch shows it and ignores further taps", arguments: [true, false])
    func pendingTapHoldsTheSwitch(requested: Bool) {
        var tap = Policy.PendingTap()
        #expect(!tap.isPending)
        #expect(tap.shows(saved: !requested) == !requested)

        #expect(tap.begin(requested) == true)
        #expect(tap.isPending)
        #expect(tap.shows(saved: !requested) == requested)
        // The second half of a double tap asks for the opposite.
        #expect(tap.begin(!requested) == false)
        #expect(tap.shows(saved: !requested) == requested)

        tap.finish()
        #expect(!tap.isPending)
        #expect(tap.shows(saved: requested) == requested)
    }

    @Test("A save that fails returns the switch to the saved setting, and the next tap counts",
          arguments: [true, false])
    func failedSaveShowsTheTrueSetting(requested: Bool) {
        var tap = Policy.PendingTap()
        #expect(tap.begin(requested) == true)
        tap.finish()
        #expect(tap.shows(saved: !requested) == !requested)
        #expect(tap.begin(requested) == true)
    }

    @Test("When a tap can't be saved the words name the setting the switch goes back to", arguments: [
        (true, "Your change couldn't be saved, so Sleep recovery is still on. Try again."),
        (false, "Your change couldn't be saved, so Sleep recovery is still off. Try again.")
    ])
    func failedSaveNamesTheTrueSetting(saved: Bool, words: String) {
        var tap = Policy.PendingTap()
        #expect(tap.begin(!saved) == true)
        tap.finish()
        #expect(SleepRecoveryCopy.notSaved(stillOn: tap.shows(saved: saved)) == words)
    }

    @Test("Those words are registered and pass the rules for what a player reads")
    func failedSaveCopyIsRegistered() {
        SleepRecoveryCopy.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "sleepRecovery" }.map(\.text)
        #expect(entries == [SleepRecoveryCopy.notSaved(stillOn: true), SleepRecoveryCopy.notSaved(stillOn: false)])
        for text in entries {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
            #expect(DeveloperWords.found(in: text).isEmpty, "\(text)")
        }
    }

    // MARK: No night twice

    @Test("Energy that starts again with sleep on counts the next night once, with no standard night beside it")
    func nightsAfterARestartCountOnce() throws {
        var policy = Policy()
        policy.recordTap(true, scope: home)
        let sleepIsOn = policy.open(inFile: nil, scope: home, anotherFileMayBeOn: false)

        // The damaged file is replaced at 09:00 on 20 October. Health is asked
        // for sleep from that instant on, so the night that ended at 06:20 and
        // was counted in the old file is not among the samples.
        let restart = utc(20, 9)
        let samples = [20, 21].map(night(endingOn:)).filter { $0.end > restart }
        var events: [RecoveryEnergyEvent] = []
        // Every read is a full one until a usable night arrives, and the
        // observer can fire again before the first result is saved.
        for _ in 0..<3 {
            let read = SleepRecoveryReconciler.reconcile(
                existingSamplesByID: [:], additions: samples, deletedSampleIDs: [], persistedEvents: events,
                authoritativeFullSnapshot: true,
                countsNightsEndingAfter: RecoveryEnergyRefreshOrchestration.measuredSleepFloor(events: events))
            for event in read.upsertedEvents {
                events = try RecoveryEnergyLedger.upsertingSleepEvent(event, in: events, schedule: schedule)
            }
        }
        events += schedule.assumedNightEvents(
            timeZone: TimeZone(identifier: "Europe/London")!, after: restart, through: utc(21, 12),
            sleepRecoveryEnabled: sleepIsOn)
        #expect(events.map(\.effectiveAt) == [utc(21, 6, 20)])
        #expect(events.allSatisfy { !$0.isAssumedNight })
    }

    private let schedule = RecoveryEnergyRulesSchedule(epochs: [
        .init(schemaVersion: 3, effectiveFrom: Date(timeIntervalSince1970: 1_792_000_000))
    ])

    private func utc(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    private func night(endingOn day: Int) -> SleepRecoverySample {
        SleepRecoverySample(id: "night-\(day)", start: utc(day - 1, 22), end: utc(day, 6, 20), value: .asleep,
                            sourceKey: "watch", isUserEntered: false, hasSleepStage: false, isAppleWatchSource: true)
    }
}

/// A phone where iOS has asked for Health, for the tests that aren't about that.
private extension SleepRecoverySettingPolicy {
    mutating func open(inFile: Bool?, scope: String, anotherFileMayBeOn: Bool) -> Bool {
        open(inFile: inFile, scope: scope, anotherFileMayBeOn: anotherFileMayBeOn, healthWasAsked: true)
    }
}

/// Kept in memory because on Linux real defaults now and then lose a value
/// just written while another suite is in use, which failed a test at random.
private final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    override func object(forKey key: String) -> Any? { values[key] }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
}
