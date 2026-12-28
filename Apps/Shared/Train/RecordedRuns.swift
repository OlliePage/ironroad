import Foundation

/// The runs this device recorded, by the ID their results will have. Every
/// workout from Apple Health has the same shape of ID, so the ID alone cannot
/// say which of them Ironroad recorded.
@MainActor
final class RecordedRuns {
    static let shared = RecordedRuns()

    private static let key = "ironroad.train.recordedRuns", most = 200
    private let defaults: UserDefaults
    private var kept: [String]
    private(set) var ids: Set<String>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        kept = defaults.stringArray(forKey: Self.key) ?? []
        ids = Set(kept)
    }

    func add(_ activityID: String) {
        guard !ids.contains(activityID) else { return }
        kept = (kept + [activityID]).suffix(Self.most)
        ids = Set(kept)
        defaults.set(kept, forKey: Self.key)
    }
}
