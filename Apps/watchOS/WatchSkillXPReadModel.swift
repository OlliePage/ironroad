import Combine
import Foundation
import IronroadCore

/// Training XP earned today and this week, for the one skill whose page is open.
@MainActor
final class WatchSkillXPReadModel: ObservableObject {
    var today: Double? { nil }
    var thisWeek: Double? { nil }
    var isReading: Bool { false }
    var failure: WatchReadFailure? { nil }
    var notes: [String] { [] }

    init(skill: Skill, settings: ConnectionSettings, rootURL: URL? = nil,
         now: @escaping @Sendable () -> Date = Date.init,
         request: @escaping @Sendable (URL, String, Skill) async throws -> SkillLedgerPayload = { _, _, _ in
             throw SkillsAPIError.notConfigured
         }) {}

    func open() async {}
    func refresh() async {}
    func close() {}
}

enum WatchSkillXPCopy {
    static func figure(_ xp: Double?, isReading: Bool) -> String { "" }
    static func updated(_ date: Date) -> String { "" }
    static func registerDisplayStrings() {}
}
