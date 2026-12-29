import Foundation
import IronroadCore

/// Which lost levels this device has told each of its players of. It is kept
/// on the device, so an iPhone, an iPad and a Watch each tell once.
public struct LevelsLostMemory {
    private struct Kept: Codable {
        /// The first day this device tells of.
        var since: Int
        var told: Set<String>
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Starts a player off here: from when this device last had their levels,
    /// so that none it already showed gone is news, or from today where they are new.
    public func begin(scope: String, lastSeen: Date?, now: Date) {
        guard kept(scope) == nil else { return }
        keep(Kept(since: Self.day(min(lastSeen ?? now, now)), told: []), scope)
    }

    public func untold(in payload: SkillsPayload, scope: String, now: Date) -> LevelsLost? {
        guard let kept = kept(scope) else { return nil }
        return LevelsLost(payload, now: now) { $0.day < kept.since || kept.told.contains($0.id) }
    }

    public func told(_ page: LevelsLost, in payload: SkillsPayload, scope: String) {
        guard var kept = kept(scope) else { return }
        // Only what the server still names, so that the list does not grow for ever.
        kept.told = kept.told.intersection((payload.levelFalls ?? []).map(\.id)).union(page.fallIDs)
        keep(kept, scope)
    }

    private static func day(_ date: Date) -> Int { Int((date.timeIntervalSince1970 / 86_400).rounded(.down)) }
    private func key(_ scope: String) -> String { "ironroad.levels-lost.v1.\(scope)" }
    private func kept(_ scope: String) -> Kept? {
        defaults.data(forKey: key(scope)).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }
    }
    private func keep(_ kept: Kept, _ scope: String) {
        defaults.set(try? JSONEncoder().encode(kept), forKey: key(scope))
    }
}
