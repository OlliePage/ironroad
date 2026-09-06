/// The six §2.11 camp states, their §9.6 idle-day thresholds, and the clip
/// sequence played moving between them. A direct port of
/// `ironroad_character.appearance.camp_state` / `.camp_transitions` and the
/// `contract.CAMP_STATES` registry they read.
///
/// Declaration order is the §2.11 registry order (standing, restless,
/// seated, unpacked, fire, camped); `CaseIterable.allCases` preserves
/// declaration order for a plain enum, so `campTransitions` relies on that
/// order directly rather than re-deriving it.
public enum CampState: String, CaseIterable, Sendable {
    case standing
    case restless
    case seated
    case unpacked
    case fire
    case camped

    /// §9.6 default threshold, in idle days (`contract.CAMP_THRESHOLDS_DEFAULT`).
    public var thresholdDays: Int {
        switch self {
        case .standing: 0
        case .restless: 2
        case .seated: 4
        case .unpacked: 7
        case .fire: 14
        case .camped: 21
        }
    }

    /// The looping clip played while resting in this state.
    public var idleClip: String {
        switch self {
        case .standing: "idle_stand"
        case .restless: "idle_restless"
        case .seated: "idle_seated"
        case .unpacked: "idle_unpacked"
        case .fire: "idle_fire"
        case .camped: "idle_camped"
        }
    }

    /// The clip played arriving at this state from the one before it in
    /// registry order; `nil` for `standing`, which nothing enters.
    public var enterClip: String? {
        switch self {
        case .standing: nil
        case .restless: "crossfade"
        case .seated: "sit_down"
        case .unpacked: "unpack"
        case .fire: "light_fire"
        case .camped: "make_camp"
        }
    }

    /// The clip played leaving this state toward `standing`; `nil` for
    /// `standing` itself.
    public var riseClip: String? {
        switch self {
        case .standing: nil
        case .restless: "crossfade"
        case .seated: "rise_seated"
        case .unpacked: "rise_unpacked"
        case .fire: "rise_fire"
        case .camped: "rise_camped"
        }
    }

    /// §2.14 camp props visible in this state, from `contract.CAMP_STATES`.
    public var props: [String] {
        switch self {
        case .standing, .restless, .seated: ["pack_worn"]
        case .unpacked: ["pack_ground"]
        case .fire: ["pack_ground", "fire"]
        case .camped: ["pack_ground", "fire", "bedroll"]
        }
    }

    /// The camp state whose threshold is the greatest one `<= idleDays`
    /// (§9.6); negative `idleDays` clamps to 0 (`standing`).
    public init(idleDays: Int) {
        let days = max(0, idleDays)
        var best: CampState = .standing
        var bestThreshold = -1
        for state in CampState.allCases where state.thresholdDays <= days && state.thresholdDays > bestThreshold {
            bestThreshold = state.thresholdDays
            best = state
        }
        self = best
    }

    /// The ordered clip-name sequence played transitioning `from` to `to`
    /// (§9.6): ascending chains each state's enter clip in registry order;
    /// descending plays the departing state's rise clip, then -- if the
    /// target is still above `standing` -- re-ascends from `standing`.
    /// Equal states transition with an empty sequence.
    public static func campTransitions(from: CampState, to: CampState) -> [String] {
        let order = CampState.allCases
        guard let start = order.firstIndex(of: from),
              let end = order.firstIndex(of: to)
        else { return [] }

        var clips: [String] = []
        if end > start {
            for ordinal in (start + 1)...end {
                if let enter = order[ordinal].enterClip {
                    clips.append(enter)
                }
            }
        } else if end < start {
            if let rise = order[start].riseClip {
                clips.append(rise)
            }
            if end > 0 {
                for ordinal in 1...end {
                    if let enter = order[ordinal].enterClip {
                        clips.append(enter)
                    }
                }
            }
        }
        return clips
    }
}
