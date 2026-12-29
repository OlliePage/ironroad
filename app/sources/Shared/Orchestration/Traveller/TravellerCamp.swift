import IronroadCore

/// What is out of the pack at each moment of making camp and of breaking it.
///
/// A movement's markers are the frames where something changes hands: the pack
/// is put down, the fire takes, the bedroll goes out (§2.10).
enum TravellerCamp {
    private static let markers: [String: [Int]] = [
        "unpack": [40], "light_fire": [55], "make_camp": [70],
        "rise_unpacked": [35], "rise_fire": [25, 55], "rise_camped": [25, 50, 80],
    ]

    /// Everything there is to see at a frame of a movement, by slot and by its
    /// name in camp. The hands are empty from sitting down until standing again.
    static func shows(_ movement: String, frame: Int, of frames: Int) -> Set<String> {
        let order = CampState.allCases
        let passed = markers[movement, default: []].filter { $0 <= frame }.count
        // Where a movement has no marker, the hands change halfway.
        let isDone = frame >= markers[movement]?.last ?? frames / 2
        var camp = CampState.standing
        var isUp = true
        if let state = order.first(where: { $0.idleClip == movement }) {
            camp = state
            isUp = state.isOnFeet
        } else if let to = order.firstIndex(where: { $0.enterClip == movement }) {
            camp = order[min(to - 1 + passed, order.count - 1)]
            isUp = order[isDone ? to : to - 1].isOnFeet
        } else if let from = order.firstIndex(where: { $0.riseClip == movement }) {
            camp = order[max(from - passed, 0)]
            isUp = isDone
        }
        return Set(camp.props).union(isUp ? ["weapon", "shield"] : [])
    }
}

private extension CampState {
    var isOnFeet: Bool { self == .standing || self == .restless }
}
