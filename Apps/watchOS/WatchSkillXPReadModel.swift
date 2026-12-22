import Combine
import Foundation
import IronroadCore

/// One answer, and when this Watch asked for it. The answer does not say which
/// day `todayXP` is for, so the moment of asking decides: one that lands after
/// midnight may still be yesterday's.
private struct WatchSkillXPReading: Codable, Sendable {
    let askedAt: Date
    let answer: SkillLedgerPayload
}

/// Training XP earned today and this week, for the one skill whose page is
/// open. Both figures are the server's own dated totals, and each is given only
/// inside the London day or week it is for, so a saved one never outlives it.
@MainActor
final class WatchSkillXPReadModel: ObservableObject {
    /// nil is unknown. A day or a week without training is a known zero.
    var today: Double? {
        guard let reading = read.value,
              SkillWeeklyXP.calendar.isDate(reading.askedAt, inSameDayAs: now()) else { return nil }
        return reading.answer.todayXP
    }
    var thisWeek: Double? {
        guard let week = read.value?.answer.weeklyXP?.last,
              week.weekStart == SkillWeeklyXP.weekStarts(containing: now()).last else { return nil }
        return week.xp
    }
    /// The twelve London weeks that end with this one, oldest first. nil unless
    /// the server sent every one of them.
    var weeks: [WeeklyXPPayload]? { nil }
    /// The newest rows of the skill's history that earned XP. Each is dated, so
    /// a saved one stays true.
    var recent: [SkillLedgerEntryPayload] { [] }
    /// A page that has not asked yet is about to.
    var isReading: Bool { read.isLoading || !isOpen }
    var failure: WatchReadFailure? { read.failure }
    var requestIdentity: ReadRequestIdentity { .current(settings) }
    /// When to ask: once for each connection, and again whenever the skill's earned
    /// total moves. That total comes from another read, and a workout scored or
    /// deleted while the page is open changes both.
    struct Occasion: Equatable {
        let connection: ReadRequestIdentity
        let earnedXP: Double
    }
    func occasion(earnedXP: Double) -> Occasion { .init(connection: requestIdentity, earnedXP: earnedXP) }
    /// What the panel says under its two figures.
    var notes: [String] {
        let known = [today, thisWeek].compactMap { $0 }.count
        var notes = isReading && known < 2 ? [WatchSkillXPCopy.reading] : []
        if let failure {
            notes.append(failure.message)
            if known > 0 { notes.append(WatchSkillXPCopy.saved) }
        }
        if known > 0, let date = read.lastSuccessfulUpdate { notes.append(WatchSkillXPCopy.updated(date)) }
        return notes
    }
    private let settings: ConnectionSettings
    private let now: @Sendable () -> Date
    private let read: WatchScopedRead<WatchSkillXPReading>
    private var isOpen = false
    private var observation: AnyCancellable?

    /// The totals come with every page of the skill's history, so this asks for
    /// the smallest page the route serves.
    init(skill: Skill, settings: ConnectionSettings, rootURL: URL? = nil,
         now: @escaping @Sendable () -> Date = Date.init,
         request: @escaping @Sendable (URL, String, Skill) async throws -> SkillLedgerPayload = {
             try await SkillsAPIClient(baseURL: $0, readKey: $1).ledger(for: $2, limit: 1)
         }) {
        self.settings = settings
        self.now = now
        let validate: @Sendable (WatchSkillXPReading) throws -> Void = { reading in
            let weeks = (reading.answer.weeklyXP ?? []).map(\.xp)
            let figures = weeks + [reading.answer.todayXP].compactMap { $0 }
            guard reading.answer.skill == skill.rawValue,
                  figures.allSatisfy({ $0.isFinite && $0 >= 0 && $0 < Double(Int.max) }) else {
                throw SkillsAPIError.malformedResponse
            }
        }
        read = .init(settings: settings,
            cache: .init(kind: "watch-skill-xp", rootURL: rootURL, validate: validate),
            cacheContext: "skill:" + skill.rawValue, validate: validate, now: now,
            request: { url, key in
                let askedAt = now()
                return WatchSkillXPReading(askedAt: askedAt, answer: try await request(url, key, skill))
            })
        observation = read.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// The page is on show, for the first time or again.
    func open() async {
        isOpen = true
        await read.refresh()
    }

    /// Pulled, or the Watch woke. A page that is closed or covered asks for nothing.
    func refresh() async {
        guard isOpen else { return }
        await read.refresh()
    }

    func close() {
        isOpen = false
        read.cancelRefresh()
    }
}

enum WatchSkillXPCopy {
    static let title = "XP earned"
    static let today = "Today"
    static let thisWeek = "This week"
    static let reading = "Reading your XP…"
    static let saved = "Showing saved XP."
    static let unavailable = "Unavailable"

    /// An unknown figure is never written as 0.
    static func figure(_ xp: Double?, isReading: Bool) -> String {
        if let xp { return XPFormat.whole(xp) }
        return isReading ? "—" : unavailable
    }

    static func updated(_ date: Date) -> String {
        "Updated \(date.formatted(date: .abbreviated, time: .shortened))"
    }

    static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "watchSkillXP") {
            [title, today, thisWeek, reading, saved, unavailable]
        }
    }
}
