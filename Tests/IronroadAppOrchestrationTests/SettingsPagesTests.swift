import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import IronroadAppOrchestration

@Suite("Settings pages")
struct SettingsPagesTests {
    @Test("The list holds every row the iPhone has always had, in the same order")
    func order() {
        let list = SettingsList()
        #expect(list.sections.map(\.title) == ["YOUR PREFERENCES", "CONNECTION & SUPPORT"])
        #expect(list.sections[0].rows == [.page(.bodyWeight), .page(.sleep), .page(.everyWorkoutCounts),
                                          .page(.mindfulness), .page(.fadingSpeed), .page(.decay), .page(.notifications),
                                          .sound])
        #expect(list.sections[1].rows == [.page(.connection), .page(.diagnostics), .page(.whatsNew), .welcome])
    }

    @Test("The Lock Screen's panel and the iPad's heart rate have their rows after the sounds, and nothing else moves")
    func workoutSwitches() {
        let plain = SettingsList(), list = SettingsList(missing: [.sleep], showsLockScreenPanel: true, showsPadHeart: true)
        #expect(list.sections[0].rows.suffix(3) == [.sound, .lockScreenPanel, .padHeart])
        #expect(list.sections[1] == plain.sections[1])
        #expect(list.pages == SettingsList(missing: [.sleep]).pages)
    }

    @Test("A row whose part of the app is not running is left out, and the others stay")
    func missing() {
        let list = SettingsList(missing: [.sleep, .decay])
        #expect(list.pages == [.bodyWeight, .everyWorkoutCounts, .mindfulness, .fadingSpeed, .notifications,
                               .connection, .diagnostics, .whatsNew])
        #expect(list.sections[0].rows.last == .sound)
        #expect(list.sections[1].rows.last == .welcome)
    }

    @Test("An iPad opens on the first page, or on Connection until there is one")
    func firstPage() {
        #expect(SettingsList().first(isConnected: true) == .bodyWeight)
        #expect(SettingsList(missing: [.bodyWeight]).first(isConnected: true) == .sleep)
        #expect(SettingsList().first(isConnected: false) == .connection)
    }

    @Test("The arrow keys step through the pages, over the rows that open nothing, and stop at each end")
    func arrows() {
        let list = SettingsList()
        #expect(list.page(1, from: .notifications) == .connection)
        #expect(list.page(-1, from: .connection) == .notifications)
        #expect(list.page(-1, from: .bodyWeight) == nil)
        #expect(list.page(1, from: .whatsNew) == nil)
        #expect(SettingsList(missing: [.sleep]).page(1, from: .sleep) == nil)
    }

    @Test("Narrowed to an iPhone, the chosen page is the one pushed, or its row is in the list")
    func crossing() {
        #expect(SettingsList.phonePath(to: nil).isEmpty)
        #expect(SettingsList.phonePath(to: .connection) == [.connection])
        for folded in [SettingsPage.sleep, .mindfulness, .decay] {
            #expect(SettingsList.phonePath(to: folded).isEmpty)
        }
    }

    @Test("Two panes fit every iPad, held either way", arguments: [
        CGSize(width: 1_209, height: 920), CGSize(width: 865, height: 1_264),
        CGSize(width: 1_043, height: 724), CGSize(width: 679, height: 1_100),
        CGSize(width: 966, height: 590), CGSize(width: 589, height: 1_000)
    ])
    func fits(size: CGSize) throws {
        let layout = try #require(SettingsPadLayout(size: size, rows: 12))
        #expect(layout.listWidth + layout.gap + layout.paneWidth == size.width)
        #expect(layout.listWidth >= 270)
        #expect(layout.paneWidth >= 300)
        #expect(layout.rowHeight >= 44)
    }

    @Test("Rows share a tall page and keep a comfortable height on a short one")
    func rowHeights() throws {
        let tall = try #require(SettingsPadLayout(size: CGSize(width: 865, height: 1_264), rows: 12))
        let short = try #require(SettingsPadLayout(size: CGSize(width: 966, height: 590), rows: 12))
        #expect(tall.rowHeight == 89)
        #expect(short.rowHeight == 64)
        #expect(tall.showsMonth)
        #expect(!short.showsMonth)
    }

    @Test("The month opens where it leaves the button under it in view", arguments: [
        (CGSize(width: 1_246, height: 886), true), (CGSize(width: 1_043, height: 724), false),
        (CGSize(width: 802, height: 1_104), true), (CGSize(width: 589, height: 997), false)
    ])
    func month(size: CGSize, isOpen: Bool) throws {
        #expect(try #require(SettingsPadLayout(size: size, rows: 12)).showsMonth == isOpen)
    }

    @Test("A page too narrow for two panes keeps the iPhone's own Settings")
    func narrow() {
        #expect(SettingsPadLayout(size: CGSize(width: SettingsPadLayout.narrowest - 1, height: 900), rows: 12) == nil)
        #expect(SettingsPadLayout(size: CGSize(width: SettingsPadLayout.narrowest, height: 900), rows: 12) != nil)
        #expect(SettingsPadLayout(size: .zero, rows: 0) == nil)
    }
}

@Suite("Settings words")
struct SettingsCopyTests {
    @Test("No sentence a player reads here carries an em dash")
    func dashes() {
        let words = SettingsPage.allCases.filter { $0.rawValue != "avatar-proof" }.map(\.title) + [
            SettingsCopy.bodyWeightDetail, SettingsCopy.workoutsDetail, SettingsCopy.mindfulnessDetail,
            SettingsCopy.notificationsDetail, SettingsCopy.diagnosticsDetail, SettingsCopy.welcomeTitle,
            SettingsCopy.welcomeDetail, SettingsCopy.sleepDetail(isOn: true), SettingsCopy.sleepDetail(isOn: false),
            SettingsCopy.sleepRestores, SettingsCopy.asleepNotCredited, SettingsCopy.prayerRule, SettingsCopy.decayRule,
            SettingsCopy.lastKnownPause, SettingsCopy.chooseFadingSpeed, SettingsCopy.fadingSpeedStarts, SettingsCopy.lastKnownSpeed, SettingsCopy.howWorkoutsEarn, SettingsCopy.howEffortIsMeasured,
            SettingsCopy.weighInRule, SettingsCopy.weightRule, SettingsCopy.retryKeeps,
            SettingsCopy.discardExplained(on: "phone"), SettingsCopy.discardExplained(on: "iPad"),
            SettingsCopy.whyNotifications, SettingsCopy.notificationsRule, SettingsCopy.deliveredQuietly,
            SettingsCopy.deliveredForNow, SettingsCopy.notificationsDenied, SettingsCopy.developerHint,
            SettingsCopy.fontCredit
        ]
        for text in words { #expect(!text.contains("—"), "\(text)") }
    }

    @Test("Counts and allowances agree with their nouns")
    func counts() {
        #expect(SettingsCopy.allowance(remainingSeconds: 28 * 86_400) == "28 days left this year")
        #expect(SettingsCopy.allowance(remainingSeconds: 1.9 * 86_400) == "1 day left this year")
        #expect(SettingsCopy.allowance(remainingSeconds: -1) == "0 days left this year")
        #expect(SettingsCopy.weighInsWaiting(1) == "1 weigh-in waiting to reach the server.")
        #expect(SettingsCopy.weighInsWaiting(3) == "3 weigh-ins waiting to reach the server.")
    }

    @Test("The iPhone's sentence about a discarded reading reads as it always has")
    func discarded() {
        #expect(SettingsCopy.discardExplained(on: "phone")
            == "This removes the retry on this phone. It does not delete a recorded measurement.")
    }

    @Test("Only an iPad is spared the words that send a player to the iPhone's Settings")
    func notConnected() {
        let iPhone = "Ironroad isn't connected yet. Add your setup code in Settings → Connection on iPhone."
        #expect(ConnectionCopy.notConnected(on: "iPhone") == iPhone)
        #expect(ConnectionCopy.notConnected(on: "Apple Watch") == iPhone)
        #expect(ConnectionCopy.notConnected(on: "iPad")
            == "Ironroad isn't connected yet. Add your setup code in Settings → Connection.")
    }
}

@Suite("Where an iPad's Health data comes from")
struct HealthSourceNoteTests {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    @Test("An iPhone says nothing", arguments: ["iPhone", "Apple Watch"])
    func iPhoneIsSilent(device: String) {
        #expect(HealthSourceNote.beforeTurningOn(device: device) == nil)
        #expect(HealthSourceNote.nothingRecent(device: device, newest: nil, now: now) == nil)
    }

    @Test("An iPad says whose Health it reads, and where to look when nothing has come for a day")
    func iPad() throws {
        let before = try #require(HealthSourceNote.beforeTurningOn(device: "iPad"))
        let nothing = try #require(HealthSourceNote.nothingRecent(device: "iPad", newest: nil, now: now))
        #expect(before == "This iPad reads the Health data of the Apple Account signed in to it.")
        #expect(!nothing.contains("—"))
        #expect(HealthSourceNote.nothingRecent(device: "iPad", newest: now.addingTimeInterval(-86_401), now: now) == nothing)
        #expect(HealthSourceNote.nothingRecent(device: "iPad", newest: now.addingTimeInterval(-86_000), now: now) == nil)
    }
}
