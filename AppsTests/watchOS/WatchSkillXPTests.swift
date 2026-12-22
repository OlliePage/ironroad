import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

/// The "XP earned" panel on a skill's page (`sh-watch-skill-receipts`): what it
/// says, when it asks, and what it must never claim.
@MainActor
@Suite("Watch skill XP earned today and this week", .serialized)
struct WatchSkillXPTests {
    @Test("Opening a skill asks once, for that skill alone, and the one answer gives both figures")
    func openingAsksOnce() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let server = SkillXPServer([.success(earned(today: 830.6, week: 2_311.5, at: fixture.clock.now))])
        let xp = fixture.page(server: server)
        #expect(shown(xp) == ["—", "—"])
        #expect(xp.notes == ["Reading your XP…"])
        await xp.open()
        #expect(shown(xp) == ["831", "2,312"])
        #expect(xp.notes == [WatchSkillXPCopy.updated(fixture.clock.now)])
        #expect(await server.requests == ["https://a.invalid read-a chest"])
    }

    /// Each night of decay is a row of the skill's history. After a break they
    /// would be all that ten rows hold, with nothing to show under Recent.
    @Test("The page asks for the ten newest rows, without decay")
    func whatThePageAsksFor() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        SentSkillXPRequests.all = []
        URLProtocol.registerClass(SentSkillXPRequests.self)
        defer { URLProtocol.unregisterClass(SentSkillXPRequests.self) }
        await fixture.pageThatAsksTheServer(.chest).open()
        try #require(SentSkillXPRequests.all.count == 1)
        let request = SentSkillXPRequests.all[0]
        #expect(request.url?.absoluteString == "https://a.invalid/skills/chest/ledger?limit=10")
        #expect(request.value(forHTTPHeaderField: "X-Ironroad-Decay-Ledger") == nil)
    }

    @Test("A known zero reads 0; a figure the server does not send reads Unavailable, never 0")
    func zeroIsNotMissing() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let now = fixture.clock.now
        let xp = fixture.page(server: SkillXPServer([
            .success(earned(today: 0, week: 0, at: now)),
            .success(earned(today: nil, week: 2_312, at: now)), // a server from before today's figure
            .success(earned(today: nil, week: nil, at: now))    // and one from before weekly history
        ]))
        await xp.open()
        #expect(shown(xp) == ["0", "0"])
        await xp.refresh()
        #expect(shown(xp) == ["Unavailable", "2,312"])
        await xp.refresh()
        #expect(shown(xp) == ["Unavailable", "Unavailable"])
        #expect(xp.failure == nil)
        #expect(xp.notes.isEmpty)
    }

    @Test("A failed refresh keeps the last good figures and says they are saved ones")
    func failureKeepsTheLastGoodFigures() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let answered = fixture.clock.now
        let xp = fixture.page(server: SkillXPServer([
            .success(earned(today: 831, week: 2_312, at: answered)), .failure(.transport)
        ]))
        await xp.open()
        fixture.clock.set("2026-09-09T11:00:00Z")
        await xp.refresh()
        #expect(shown(xp) == ["831", "2,312"])
        #expect(xp.notes == [WatchReadFailure.unavailable.message, "Showing saved XP.", WatchSkillXPCopy.updated(answered)])
        #expect(WatchSkillXPCopy.updated(answered).hasPrefix("Updated "))
    }

    @Test("Without a network the page has its saved figures before it asks for new ones")
    func savedFiguresAreThereAtOnce() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let answered = fixture.clock.now
        await fixture.page(server: SkillXPServer([.success(earned(today: 831, week: 2_312, at: answered))])).open()
        fixture.clock.set("2026-09-09T13:29:00Z")
        let again = fixture.page(server: SkillXPServer([.failure(.transport)]))
        #expect(shown(again) == ["831", "2,312"])
        #expect(again.notes == [WatchSkillXPCopy.updated(answered)], "Five hours old, and it says so.")
        await again.open()
        #expect(shown(again) == ["831", "2,312"])
        #expect(again.failure == .unavailable)
    }

    /// The totals above and below the panel come from another read. Without this,
    /// a workout scored while the page is open moves them and leaves Today at 0.
    @Test("The page asks again when the skill's earned total moves or the connection changes, and not otherwise")
    func asksAgainWhenTheTotalMoves() {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let xp = fixture.page(server: SkillXPServer([]))
        let opened = xp.occasion(earnedXP: 4_000)
        #expect(xp.occasion(earnedXP: 4_000) == opened)
        #expect(xp.occasion(earnedXP: 4_831) != opened)
        #expect(xp.occasion(earnedXP: 3_169) != opened)
        fixture.connect(to: "b", generation: 2)
        #expect(xp.occasion(earnedXP: 4_000) != opened)
    }

    @Test("With nothing saved, a failed read and a Watch that is not set up each say why")
    func nothingSaved() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let offline = fixture.page(server: SkillXPServer([.failure(.transport)]))
        await offline.open()
        #expect(shown(offline) == ["Unavailable", "Unavailable"])
        #expect(offline.notes == [WatchReadFailure.unavailable.message])

        let unconnected = SkillXPFixture(connected: false)
        defer { unconnected.clean() }
        let server = SkillXPServer([.success(earned(today: 831, week: 2_312, at: unconnected.clock.now))])
        let xp = unconnected.page(server: server)
        await xp.open()
        #expect(shown(xp) == ["Unavailable", "Unavailable"])
        #expect(xp.notes == [WatchReadFailure.connectionRequired.message])
        #expect(await server.requests.isEmpty)
    }

    @Test("A saved figure is today's only inside its own London day", arguments: [
        // Wednesday 23:30 in London, then Thursday 00:10: one UTC date, two days.
        ("2026-09-09T22:30:00Z", "2026-09-09T23:10:00Z", "—", "Unavailable"),
        // Thursday 00:10 in London, then 09:00: two UTC dates, one day.
        ("2026-09-09T23:10:00Z", "2026-09-10T08:00:00Z", "831", "831")
    ])
    func savedFigureBelongsToItsDay(_ saved: String, _ opened: String, _ reading: String, _ read: String) async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        fixture.clock.set(saved)
        let leftOpen = fixture.page(server: SkillXPServer([.success(earned(today: 831, week: 2_312, at: fixture.clock.now))]))
        await leftOpen.open()
        #expect(shown(leftOpen) == ["831", "2,312"])
        fixture.clock.set(opened)
        #expect(shown(leftOpen) == [read, "2,312"])
        let again = fixture.page(server: SkillXPServer([.failure(.transport)]))
        #expect(shown(again) == [reading, "2,312"])
        await again.open()
        #expect(shown(again) == [read, "2,312"]) // It is still the same week.
    }

    @Test("Last week's saved figure is not this week's")
    func savedFigureBelongsToItsWeek() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        fixture.clock.set("2026-09-13T22:30:00Z") // Sunday 23:30 in London
        let sunday = fixture.page(server: SkillXPServer([.success(earned(today: 831, week: 2_312, at: fixture.clock.now))]))
        await sunday.open()
        #expect(shown(sunday) == ["831", "2,312"])
        fixture.clock.set("2026-09-13T23:10:00Z") // Monday 00:10
        let monday = fixture.page(server: SkillXPServer([.failure(.transport)]))
        await monday.open()
        #expect(shown(monday) == ["Unavailable", "Unavailable"])
        #expect(monday.notes == [WatchReadFailure.unavailable.message]) // No saved XP is on show.
    }

    @Test("The twelve weeks are there only when the server sent every one of them, ending with this week")
    func weeksAreCompleteOrAbsent() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let now = fixture.clock.now
        let full = earned(today: 831, week: 2_312, at: now)
        let twelve = try #require(full.weeklyXP)
        let five = SkillLedgerPayload(skill: full.skill, displayName: full.displayName, activeEffects: [], entries: [],
            hasMore: false, weeklyXP: Array(twelve.suffix(5)), todayXP: 831)
        let xp = fixture.page(server: SkillXPServer([
            .success(five), .success(earned(today: 831, week: nil, at: now)), .success(full)
        ]))
        await xp.open()
        #expect(xp.weeks == nil)
        #expect(shown(xp) == ["831", "2,312"]) // This week's own figure is whole.
        await xp.refresh()
        #expect(xp.weeks == nil)
        await xp.refresh()
        #expect(twelve.count == 12)
        #expect(xp.weeks == twelve)
        fixture.clock.set("2026-09-14T08:00:00Z") // the next Monday
        #expect(xp.weeks == nil)
    }

    @Test("Recent is the newest three rows that earned XP: nothing granted, lost, corrected or removed since")
    func recentRows() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let now = fixture.clock.now
        let rows = [
            contribution("night", kind: SkillLedgerEntryKind.decay), contribution("bench"), contribution("deleted", removed: true),
            contribution("lamp", kind: "granted"), contribution("press"),
            contribution("correction", kind: SkillLedgerEntryKind.awardAdjustment), contribution("dips"), contribution("older")
        ]
        let xp = fixture.page(server: SkillXPServer([
            .success(earned(today: 831, week: 2_312, at: now, entries: rows)), .failure(.transport)
        ]))
        #expect(xp.recent.isEmpty)
        await xp.open()
        #expect(xp.recent.map(\.id) == ["bench", "press", "dips"])
        // The next Monday, without a network: both totals have gone, the dated rows are still true.
        fixture.clock.set("2026-09-14T08:00:00Z")
        await xp.refresh()
        #expect(shown(xp) == ["Unavailable", "Unavailable"])
        #expect(xp.recent.map(\.id) == ["bench", "press", "dips"])
        #expect(xp.notes == [WatchReadFailure.unavailable.message, "Showing saved XP.", WatchSkillXPCopy.updated(now)])
    }

    @Test("An answer that lands after midnight belongs to the day it was asked for")
    func answerThatCrossesMidnight() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let clock = fixture.clock
        clock.set("2026-09-09T22:59:59Z")
        let xp = fixture.page { _, _, _ in
            clock.set("2026-09-09T23:00:01Z")
            return earned(today: 831, week: 2_312, at: clock.now)
        }
        await xp.open()
        #expect(shown(xp) == ["Unavailable", "2,312"])
        await xp.refresh()
        #expect(shown(xp) == ["831", "2,312"])
    }

    @Test("Nothing crosses to another account, neither saved figures nor an answer still on its way")
    func nothingCrossesAccounts() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let now = fixture.clock.now
        let server = SkillXPServer([
            .success(earned(today: 831, week: 2_312, at: now)), .success(earned(today: 900, week: 9_000, at: now))
        ], holdsLast: true)
        let xp = fixture.page(server: server)
        await xp.open()
        try #require(shown(xp) == ["831", "2,312"])
        let late = Task { await xp.refresh() }
        try await server.waitUntilHeld()
        fixture.connect(to: "b", generation: 2)
        #expect(xp.today == nil && xp.thisWeek == nil)
        await server.release()
        await late.value
        #expect(xp.today == nil && xp.thisWeek == nil)
        #expect(fixture.page(server: SkillXPServer([])).today == nil)
        fixture.connect(to: "a", generation: 3)
        #expect(fixture.page(server: SkillXPServer([])).today == 831)
    }

    @Test("Each skill keeps its own figures, and an answer about another skill is refused")
    func skillsStayApart() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let answer = earned(.chest, today: 831, week: 2_312, at: fixture.clock.now)
        let chest = fixture.page(.chest, server: SkillXPServer([.success(answer)]))
        await chest.open()
        #expect(shown(chest) == ["831", "2,312"])
        let back = fixture.page(.back, server: SkillXPServer([.success(answer)]))
        #expect(back.today == nil && back.thisWeek == nil)
        await back.open()
        #expect(shown(back) == ["Unavailable", "Unavailable"])
        #expect(back.failure == .invalidResponse)
        #expect(fixture.page(.chest, server: SkillXPServer([])).today == 831)
    }

    @Test("A closed page asks for nothing and drops an answer still on its way")
    func closedPageAsksForNothing() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let server = SkillXPServer([.success(earned(today: 831, week: 2_312, at: fixture.clock.now))], holdsLast: true)
        let xp = fixture.page(server: server)
        await xp.refresh() // The Watch wakes before the page has opened.
        #expect(await server.requests.isEmpty)
        let opening = Task { await xp.open() }
        try await server.waitUntilHeld()
        xp.close()
        await server.release()
        await opening.value
        #expect(xp.today == nil && xp.thisWeek == nil)
        #expect(fixture.page(server: SkillXPServer([])).today == nil)
        await xp.refresh() // It wakes again with the page closed.
        #expect(await server.requests.count == 1)
    }

    @Test("Figures that cannot be real are refused and the last good ones stay")
    func impossibleFiguresAreRefused() async throws {
        let fixture = SkillXPFixture()
        defer { fixture.clean() }
        let now = fixture.clock.now
        let impossible = [Double.nan, -1, .infinity, 1e30].flatMap { bad in
            [earned(today: bad, week: 2_000, at: now), earned(today: 700, week: bad, at: now)]
        }
        let answers = [earned(today: 831, week: 2_312, at: now)] + impossible
        let xp = fixture.page(server: SkillXPServer(answers.map { .success($0) }))
        await xp.open()
        for _ in impossible {
            await xp.refresh()
            #expect(shown(xp) == ["831", "2,312"])
            #expect(xp.failure == .invalidResponse)
        }
    }

    @Test("Every fixed line of the panel is registered and passes the app-wide speech rule")
    func registeredCopyPassesPolicy() {
        WatchSkillXPCopy.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "watchSkillXP" }
        #expect(!entries.isEmpty)
        for entry in entries {
            let violations = DisplayCopyPolicy.violations(in: entry.text, context: entry.context)
                + DeveloperWords.found(in: entry.text)
            #expect(violations.isEmpty, "\"\(entry.text)\" contains \(violations)")
        }
    }

    @Test("Every state of the panel draws at both Watch widths, and no two look the same")
    func panelStates() async throws {
        let fixture = SkillXPFixture(), overnight = SkillXPFixture(), unconnected = SkillXPFixture(connected: false)
        defer { [fixture, overnight, unconnected].forEach { $0.clean() } }
        let now = fixture.clock.now
        // One skill per state: each keeps its own saved figures.
        let states: [(name: String, xp: WatchSkillXPReadModel)] = [
            ("reading", fixture.page(.chest, server: SkillXPServer([]))),
            ("earned", await fixture.opened(.back, [.success(earned(.back, today: 831, week: 2_312, at: now))])),
            ("other-weeks", await fixture.opened(.core, [.success(earned(.core, today: 831, week: 2_312, before: 1_800, at: now))])),
            ("recent", await fixture.opened(.forearms, [.success(earned(.forearms, today: 831, week: 2_312, at: now, entries: [
                contribution("Farmer's Walk"), contribution("Wrist Curl (Barbell)"), contribution("Reverse Curl", xp: 95)
            ]))])),
            // The same rows on the same day of the year before.
            ("recent-year-before", await fixture.opened(.calves, [.success(earned(.calves, today: 831, week: 2_312, at: now, entries: [
                contribution("Farmer's Walk", daysEarlier: 365), contribution("Wrist Curl (Barbell)", daysEarlier: 365),
                contribution("Reverse Curl", xp: 95, daysEarlier: 365)
            ]))])),
            ("zero", await fixture.opened(.biceps, [.success(earned(.biceps, today: 0, week: 0, before: 0, at: now))])),
            ("no-today", await fixture.opened(.triceps, [.success(earned(.triceps, today: nil, week: 2_312, at: now))])),
            ("saved", await fixture.opened(.shoulders, [
                .success(earned(.shoulders, today: 831, week: 2_312, at: now)), .failure(.transport)
            ])),
            ("new-day", await overnight.opened(.chest, [
                .success(earned(today: 831, week: 2_312, at: now)), .failure(.transport)
            ])),
            ("failed", await fixture.opened(.quads, [.failure(.transport)])),
            ("not-set-up", await unconnected.opened(.chest, []))
        ]
        overnight.clock.set("2026-09-10T08:29:00Z")
        for (size, width): (String, CGFloat) in [("small", 162), ("wide", 198)] {
            var pictures = Set<Data>()
            for state in states {
                pictures.insert(try picture(of: state.xp, width: width, name: "watch-skill-xp-\(state.name)-\(size).png"))
            }
            #expect(pictures.count == states.count)
        }
    }

    /// The panel's pixels, also saved for review beside the other Watch renders.
    private func picture(of xp: WatchSkillXPReadModel, width: CGFloat, name: String) throws -> Data {
        let renderer = ImageRenderer(content: WatchSkillXPPanel(xp: xp).padding(4).frame(width: width)
            .background(WatchMasterStyle.background).environment(\.colorScheme, .dark))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let directory = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let output = directory.appendingPathComponent(name)
        let destination = try #require(CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return try #require(image.dataProvider?.data) as Data
    }
}

private typealias SkillXPAnswer = Result<SkillLedgerPayload, SkillsAPIError>

/// Today's and this week's figures as the panel writes them.
@MainActor
private func shown(_ xp: WatchSkillXPReadModel) -> [String] {
    [xp.today, xp.thisWeek].map { WatchSkillXPCopy.figure($0, isReading: xp.isReading) }
}

/// A server's totals at `date`. The eleven weeks before it carry another figure.
private func earned(_ skill: Skill = .chest, today: Double?, week: Double?, before: Double = 555, at date: Date,
                    entries: [SkillLedgerEntryPayload] = []) -> SkillLedgerPayload {
    let starts = SkillWeeklyXP.weekStarts(containing: date)
    return SkillLedgerPayload(skill: skill.rawValue, displayName: skill.displayName, activeEffects: [], entries: entries,
        hasMore: false, weeklyXP: week.map { xp in
            starts.map { WeeklyXPPayload(weekStart: $0, xp: $0 == starts.last ? xp : before) }
        }, todayXP: today)
}

/// A row of the skill's history, named after its exercise.
private func contribution(_ name: String, xp: Double = 277, kind: String = "earned",
                          removed: Bool? = nil, daysEarlier: Double = 0) -> SkillLedgerEntryPayload {
    .init(id: name, workoutID: "w-" + name, workoutTitle: "Push",
        occurredAt: Date(timeIntervalSince1970: 1_788_938_400 - daysEarlier * 86_400),
        exerciseIndex: 0, exerciseTitle: name, setCount: 3, xp: xp, kind: kind, detailsAvailable: true, sourceRemoved: removed)
}

@MainActor
private struct SkillXPFixture {
    let settings: ConnectionSettings
    let clock = SkillXPClock("2026-09-09T08:29:00Z")
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let suite = "watch-skill-xp-\(UUID().uuidString)"

    init(connected: Bool = true) {
        settings = ConnectionSettings(defaults: UserDefaults(suiteName: suite)!, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil },
            watchProfileLoader: { _ in .missing }, watchProfileWriter: { _ in 0 })
        if connected { connect(to: "a", generation: 1) }
    }

    /// The way a connection reaches the Watch, so an open page hears of the change.
    func connect(to account: String, generation: Int64) {
        let transfer = WatchConnectionTransfer(configuration: .init(serverURL: "https://\(account).invalid",
            readKey: "read-\(account)", notificationWriteKey: "", connectivityGeneration: generation),
            snapshot: .initial())
        #expect(settings.applyTransferredContext(transfer))
    }

    func page(_ skill: Skill = .chest, server: SkillXPServer) -> WatchSkillXPReadModel {
        page(skill) { try await server.answer($0, $1, $2) }
    }

    func page(_ skill: Skill = .chest,
              request: @escaping @Sendable (URL, String, Skill) async throws -> SkillLedgerPayload) -> WatchSkillXPReadModel {
        let clock = clock
        return WatchSkillXPReadModel(skill: skill, settings: settings, rootURL: root, now: { clock.now }, request: request)
    }

    /// A page that sends its own request.
    func pageThatAsksTheServer(_ skill: Skill) -> WatchSkillXPReadModel {
        let clock = clock
        return WatchSkillXPReadModel(skill: skill, settings: settings, rootURL: root, now: { clock.now })
    }

    /// A page that has opened, and refreshed once for each answer after the first.
    func opened(_ skill: Skill, _ answers: [SkillXPAnswer]) async -> WatchSkillXPReadModel {
        let xp = page(skill, server: SkillXPServer(answers))
        await xp.open()
        for _ in answers.dropFirst() { await xp.refresh() }
        return xp
    }

    func clean() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }
}

/// Every request sent to the fixture's first account. None gets an answer.
private final class SentSkillXPRequests: URLProtocol {
    nonisolated(unsafe) static var all: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "a.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.all.append(request)
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
    override func stopLoading() {}
}

/// A clock the test moves by hand.
private final class SkillXPClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date

    init(_ text: String) { date = ISO8601DateFormatter().date(from: text)! }

    var now: Date { lock.withLock { date } }

    func set(_ text: String) {
        let next = ISO8601DateFormatter().date(from: text)!
        lock.withLock { date = next }
    }
}

/// Gives its answers in order, remembers who asked for what, and can hold the
/// last answer back until the test lets it go.
private actor SkillXPServer {
    private(set) var requests: [String] = []
    private var answers: [SkillXPAnswer]
    private let holdsLast: Bool
    private var held: CheckedContinuation<Void, Never>?

    init(_ answers: [SkillXPAnswer], holdsLast: Bool = false) {
        self.answers = answers
        self.holdsLast = holdsLast
    }

    func answer(_ url: URL, _ key: String, _ skill: Skill) async throws -> SkillLedgerPayload {
        requests.append("\(url.absoluteString) \(key) \(skill.rawValue)")
        guard !answers.isEmpty else { throw SkillsAPIError.transport }
        let next = answers.removeFirst()
        if holdsLast, answers.isEmpty { await withCheckedContinuation { held = $0 } }
        return try next.get()
    }

    func waitUntilHeld() async throws {
        let deadline = Date().addingTimeInterval(5)
        while held == nil && Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        try #require(held != nil)
    }

    func release() {
        held?.resume()
        held = nil
    }
}
