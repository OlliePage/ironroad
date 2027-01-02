import Foundation

/// The exercises there are to record by themselves. One outdoors and one in the
/// gym are two, with their own history and their own words (Ollie, 28 December 2026).
extension WorkoutRecordingKind {
    /// Run, Walk, Cycle, Swim, Row, each outdoors first.
    public static let exercises: [[WorkoutRecordingKind]] = [ActivityType.running, .walking, .cycling, .swimming, .rowing].map { activity in
        [false, true].map { WorkoutRecordingKind(activity: activity, isIndoor: $0) }
    }

    /// "Run", for both of its kinds.
    public var family: String {
        switch activity {
        case .running: "Run"
        case .walking: "Walk"
        case .cycling: "Cycle"
        case .swimming: "Swim"
        case .rowing: "Row"
        default: ActivityDisplayCopy.title(for: activity)
        }
    }

    /// Which of the two it is, where the family stands beside it.
    public var choice: String {
        switch (activity, isIndoor) {
        case (.running, true), (.walking, true): "Treadmill"
        case (.cycling, true): "Gym bike"
        case (.swimming, false): "Open water"
        case (.swimming, true): "Pool"
        case (.rowing, true): "Machine"
        case (_, true): "Indoors"
        case (_, false): "Outdoors"
        }
    }

    public var name: String {
        switch (activity, isIndoor) {
        case (.running, false): "Outdoor run"
        case (.running, true): "Treadmill run"
        case (.walking, false): "Outdoor walk"
        case (.walking, true): "Treadmill walk"
        case (.cycling, false): "Outdoor cycle"
        case (.cycling, true): "Gym bike"
        case (.swimming, false): "Open water swim"
        case (.swimming, true): "Pool swim"
        case (.rowing, false): "Outdoor row"
        case (.rowing, true): "Rowing machine"
        default: ActivityDisplayCopy.title(for: activity)
        }
    }

    /// Whether an iPhone taken along can say how far it was. It hears nothing under water.
    public var isMeasured: Bool { !isIndoor && activity != .swimming }

    /// Whether an iPhone taken along can tell how far by the player's steps, where it has no satellites: on a treadmill.
    public var countsSteps: Bool { isIndoor && [.running, .walking].contains(activity) }

    /// Whether every heart-rate reading of it is kept on the iPhone (`HeartTraceFiles`): where a machine may say nothing of how far it was.
    public var keepsHeart: Bool { isIndoor && [.cycling, .rowing, .running, .walking].contains(activity) }

    /// The sort of machine it is done on, which can be joined to say how far (`MachineSession`). Nil for any other.
    public var machine: MachineKind? {
        switch (activity, isIndoor) {
        case (.running, true), (.walking, true): .running
        case (.cycling, true): .cycling
        case (.rowing, true): .rowing
        default: nil
        }
    }

    /// Whether it is drawn on its way. There is no picture of a swim that moves.
    public var hasRoad: Bool { [.running, .walking, .cycling, .rowing].contains(activity) }

    /// The exercise that is drawn doing this, as `ActivityType.pictureTemplateID`. Hevy has no row outdoors.
    public var pictureTemplateID: String? {
        switch (activity, isIndoor) {
        case (.running, false): "AC1BB830"
        case (.running, true), (.walking, true): "243710DE"
        case (.cycling, true): "213AB238"
        case (.rowing, false): "outdoor-row"
        default: activity.pictureTemplateID
        }
    }

    /// Hevy's exercise that is this one. Hevy has one swim and one row, and calls the row a machine.
    public init?(templateID: String) {
        switch templateID {
        case "AC1BB830": self.init(activity: .running, isIndoor: false)
        case "243710DE": self.init(activity: .running, isIndoor: true)
        case "33EDD7DB": self.init(activity: .walking, isIndoor: false)
        case "D8F7F851": self.init(activity: .cycling, isIndoor: false)
        case "213AB238", "7FD2EC3E": self.init(activity: .cycling, isIndoor: true)
        case "B60A678F": self.init(activity: .swimming, isIndoor: true)
        case "0222DB42": self.init(activity: .rowing, isIndoor: true)
        default: return nil
        }
    }
}

extension ActivityType {
    /// A row and a swim are told in metres, as the machine and the pool tell them.
    public var isToldInMetres: Bool { self == .rowing || self == .swimming }
}
