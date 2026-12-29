/// What an exercise's sets were last time, set beside the ones planned now.
/// Warm-ups pair with warm-ups, and every other kind together, in order.
public enum LastTime {
    /// Last time's partner of the planned set at `index`. Nil when there were
    /// fewer of that sort.
    public static func set(_ index: Int, of planned: [LoggedSet], in last: [LoggedSet]) -> LoggedSet? {
        let partners = last.filter { $0.isWarmUp == planned[index].isWarmUp }
        let place = planned[..<index].count { $0.isWarmUp == planned[index].isWarmUp }
        return partners.indices.contains(place) ? partners[place] : nil
    }

    /// The weight each planned set is offered: its partner's, or that of the
    /// last of its sort where there were fewer, else the routine's, else none.
    /// START and the TRAIN card both use this, so they promise the same.
    public static func offeredWeights(_ planned: [LoggedSet], last: [LoggedSet]) -> [Double?] {
        planned.indices.map { index in
            let partner = set(index, of: planned, in: last) ?? last.last { $0.isWarmUp == planned[index].isWarmUp }
            return partner?.weightKilograms ?? planned[index].weightKilograms
        }
    }
}

extension LoggedSet {
    public var isWarmUp: Bool { kind == "warmup" }
}
