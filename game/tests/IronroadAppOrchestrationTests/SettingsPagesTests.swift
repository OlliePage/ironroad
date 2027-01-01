import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import IronroadAppOrchestration

@Suite("Settings pages")
struct SettingsPagesTests {
    @Test("The list holds every row, in order, with Connectors above them all")
    func order() {
        let list = SettingsList(showsVibration: true, showsLockScreenPanel: true)
        #expect(list.sections.map(\.title) == ["", "YOU", "ATROPHY", "ALERTS, SOUND AND FEEL", ""])
        #expect(list.sections.map(\.rows) == [
            [.page(.connectors)], [.page(.name), .page(.bodyWeight)], [.page(.fadingSpeed), .pause],
            [.page(.notifications), .sound, .vibration, .lockScreenPanel], [.page(.wiki), .page(.whatsNew), .page(.privacy)]
        ])
        #expect(SettingsList().sections[3].rows == [.page(.notifications), .sound], "an iPad cannot vibrate")
    }

    @Test("A row whose part of the app is not running is left out, and so is a heading with no rows")
    func missing() {
        let list = SettingsList(missing: [.page(.fadingSpeed), .pause, .page(.name)])
        #expect(list.pages == [.connectors, .bodyWeight, .notifications, .wiki, .whatsNew, .privacy])
        #expect(!list.sections.contains { $0.title == "ATROPHY" })
    }

    @Test("An iPad opens on Connectors, or where the player signs in until they have")
    func firstPage() {
        #expect(SettingsList().first(isConnected: true) == .connectors)
        #expect(SettingsList().first(isConnected: false) == .connection)
    }

    @Test("The arrow keys step through the pages, over the switches, and stop at each end")
    func arrows() {
        let list = SettingsList()
        #expect(list.page(1, from: .notifications) == .wiki)
        #expect(list.page(1, from: .wiki) == .whatsNew)
        #expect(list.page(1, from: .fadingSpeed) == .notifications)
        #expect(list.page(-1, from: .connectors) == nil)
        #expect(list.page(1, from: .privacy) == nil)
        #expect(list.page(1, from: .heartRates) == .name, "from inside Connectors, as from its row")
        #expect(SettingsList(missing: [.page(.name)]).page(1, from: .name) == nil)
    }

    @Test("Narrowed to an iPhone, the chosen page is on top of those it was opened from, so that Back leads through them")
    func crossing() {
        #expect(SettingsList.phonePath(to: nil).isEmpty)
        #expect(SettingsList.phonePath(to: .wiki) == [.wiki])
        #expect(SettingsList.phonePath(to: .privacy) == [.privacy])
        #expect(SettingsList.phonePath(to: .connection) == [.connectors, .connection])
        #expect(SettingsList.phonePath(to: .heartRates) == [.connectors, .health, .heartRates])
        let inTheList = Set(SettingsList().pages)
        for page in SettingsPage.allCases where page.rawValue != "avatar-proof" { #expect(inTheList.contains(page.path[0])) }
    }

    @Test("Two panes fit every iPad, held either way", arguments: [
        CGSize(width: 1_209, height: 920), CGSize(width: 865, height: 1_264),
        CGSize(width: 1_043, height: 724), CGSize(width: 679, height: 1_100),
        CGSize(width: 966, height: 590), CGSize(width: 589, height: 1_000)
    ])
    func fits(size: CGSize) throws {
        let layout = try #require(SettingsPadLayout(size: size, rows: 11))
        #expect(layout.listWidth + layout.gap + layout.paneWidth == size.width)
        #expect(layout.listWidth >= 270)
        #expect(layout.paneWidth >= 300)
        #expect(layout.rowHeight >= 44)
    }

    @Test("Rows share a tall page and keep a comfortable height on a short one")
    func rowHeights() throws {
        let tall = try #require(SettingsPadLayout(size: CGSize(width: 865, height: 1_264), rows: 11))
        let short = try #require(SettingsPadLayout(size: CGSize(width: 966, height: 590), rows: 11))
        #expect(tall.rowHeight == 76)
        #expect(short.rowHeight == 56)
        #expect(tall.showsMonth)
        #expect(!short.showsMonth)
    }

    @Test("The month opens where it leaves the button under it in view", arguments: [
        (CGSize(width: 1_246, height: 886), true), (CGSize(width: 1_043, height: 724), false),
        (CGSize(width: 802, height: 1_104), true), (CGSize(width: 589, height: 997), false)
    ])
    func month(size: CGSize, isOpen: Bool) throws {
        #expect(try #require(SettingsPadLayout(size: size, rows: 11)).showsMonth == isOpen)
    }

    @Test("A page too narrow for two panes keeps the iPhone's own Settings")
    func narrow() {
        #expect(SettingsPadLayout(size: CGSize(width: SettingsPadLayout.narrowest - 1, height: 900), rows: 11) == nil)
        #expect(SettingsPadLayout(size: CGSize(width: SettingsPadLayout.narrowest, height: 900), rows: 11) != nil)
        #expect(SettingsPadLayout(size: .zero, rows: 0) == nil)
    }
}

@Suite("Settings words")
struct SettingsCopyTests {
    @Test("No sentence a player reads here carries an em dash")
    func dashes() {
        let words = SettingsPage.allCases.filter { $0.rawValue != "avatar-proof" }.map(\.title) + [
            SettingsCopy.pauseOffer, SettingsCopy.vibrationDetail, SettingsCopy.welcomeTitle, SettingsCopy.accountDetail,
            SettingsCopy.healthDetail, SettingsCopy.watchDetail, SettingsCopy.missingDetail, SettingsCopy.accountIntro,
            SettingsCopy.healthIntro, SettingsCopy.watchIntro, SettingsCopy.watchNotPaired, SettingsCopy.watchOnIPhone,
            SettingsCopy.sleepOn, SettingsCopy.sleepOff, SettingsCopy.mindfulOn, SettingsCopy.mindfulOff, SettingsCopy.heartRatesDetail,
            SettingsCopy.sleepRestores, SettingsCopy.asleepNotCredited, SettingsCopy.prayerRule,
            SettingsCopy.fadingSpeedStarts, SettingsCopy.lastKnownSpeed, SettingsCopy.howWorkoutsEarn, SettingsCopy.howEffortIsMeasured,
            SettingsCopy.developerShown, SettingsCopy.developerHidden,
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
        let whole = 28 * 86_400.0
        #expect(SettingsCopy.allowance(remainingSeconds: whole, of: whole) == "Four weeks a year, if you need it")
        #expect(SettingsCopy.allowance(remainingSeconds: nil, of: nil) == SettingsCopy.pauseOffer)
        #expect(SettingsCopy.allowance(remainingSeconds: 1.9 * 86_400, of: whole) == "1 day left this year")
        #expect(SettingsCopy.allowance(remainingSeconds: 9 * 86_400, of: whole) == "9 days left this year")
        #expect(SettingsCopy.allowance(remainingSeconds: -1, of: whole) == "0 days left this year")
        #expect(SettingsCopy.weighInsWaiting(1) == "1 weigh-in waiting to reach the server.")
        #expect(SettingsCopy.weighInsWaiting(3) == "3 weigh-ins waiting to reach the server.")
    }

    @Test("The iPhone's sentence about a discarded reading reads as it always has")
    func discarded() {
        #expect(SettingsCopy.discardExplained(on: "phone")
            == "This removes the retry on this phone. It does not delete a recorded measurement.")
    }

    @Test("Every device is told to sign in on itself, and nobody is asked for a code")
    func notConnected() {
        for words in [ConnectionCopy.notConnected, ConnectionCopy.needsFullAccess(to: "rub lamps"), ConnectionCopy.signInHintOnWatch] {
            #expect(words.lowercased().contains("sign in") && !words.contains("code"))
        }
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
