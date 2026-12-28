import Foundation

extension TrainPanelState {
    /// A run or a walk on the Lock Screen. Its words are those of the run's own
    /// page, so the two never differ, and what is not known is nil.
    public struct Run: Codable, Hashable, Sendable {
        /// A level on the strip, from 0 to 1 along it.
        public struct Mark: Codable, Hashable, Sendable {
            public let skill: Skill
            public let at: Double
            public let isReached: Bool

            public init(skill: Skill, at: Double, isReached: Bool) {
                self.skill = skill
                self.at = at
                self.isReached = isReached
            }
        }

        public struct Strip: Codable, Hashable, Sendable {
            /// "25,377 XP".
            public let xp: String
            /// "62 in 820 m".
            public let next: String?
            public let progress: Double
            public let ghost: Double?
            public let marks: [Mark]
            /// The run has an end that was chosen.
            public let hasFlag: Bool

            public init(xp: String, next: String?, progress: Double, ghost: Double?, marks: [Mark], hasFlag: Bool) {
                self.xp = xp
                self.next = next
                self.progress = progress
                self.ghost = ghost
                self.marks = marks
                self.hasFlag = hasFlag
            }
        }

        public struct Ghost: Codable, Hashable, Sendable {
            public let name: String
            /// "+14 m".
            public let gap: String
            public let isInFront: Bool

            public init(name: String, gap: String, isInFront: Bool) {
                self.name = name
                self.gap = gap
                self.isInFront = isInFront
            }
        }

        /// "4.18" kilometres, or "3,483" metres of a row. Nil where nothing measures it, and the clock then has its place.
        public let distance: String?
        /// Now minus the time that is counted, so that the clock runs by itself.
        public let countsFrom: Date
        public let pausedAt: Date?
        public let beats: String?
        public let pace: String?
        public let ghost: Ghost?
        public let strip: Strip?
        public let writtenAt: Date
        /// Whose units its figures are in. Nil for a run or a walk, and in what an older app wrote.
        public let activity: ActivityType?
        /// The pace is for 500 m, and the distance is in metres.
        public var isRow: Bool { activity == .rowing }
        /// The pace is a ride's speed.
        public var isRide: Bool { activity == .cycling }

        public init(distance: String?, countsFrom: Date, pausedAt: Date?, beats: String?, pace: String?, ghost: Ghost?, strip: Strip?, writtenAt: Date,
                    activity: ActivityType? = nil) {
            self.distance = distance
            self.countsFrom = countsFrom
            self.pausedAt = pausedAt
            self.beats = beats
            self.pace = pace
            self.ghost = ghost
            self.strip = strip
            self.writtenAt = writtenAt
            self.activity = activity
        }

        /// Whether any figure here will be wrong if nobody writes it again. A
        /// clock will not, and neither will a run that stands still.
        var hasPassingFigures: Bool { pausedAt == nil && (distance != nil || beats != nil) }

        // MARK: - What is drawn

        /// One of those beside the largest, each above its word.
        public enum Figure: Hashable, Sendable {
            case heart(String), pace(String), gap(Ghost), time, paused(Date)
        }

        /// Up to three, of which time has the last place when there is room.
        public var figures: [Figure] {
            var figures = [beats.map(Figure.heart), pace.map(Figure.pace), ghost.map(Figure.gap)].compactMap { $0 }
            // With no distance the clock is already the largest.
            if distance != nil, figures.count < 3 { figures.append(.time) }
            if let pausedAt { figures.append(.paused(pausedAt)) }
            return figures
        }

        /// The app has closed, or been put to sleep: what still holds without it.
        /// How far you had come does, and so does the clock, which goes by dates.
        public func shown(isStale: Bool) -> Run {
            guard isStale, hasPassingFigures else { return self }
            let strip = strip.map { Strip(xp: $0.xp, next: nil, progress: $0.progress, ghost: nil, marks: $0.marks, hasFlag: $0.hasFlag) }
            return Run(distance: distance, countsFrom: countsFrom, pausedAt: nil, beats: nil, pace: nil, ghost: nil, strip: strip, writtenAt: writtenAt,
                       activity: activity)
        }

        /// Whether the panel asks for the app to be opened. A clock alone needs nobody.
        public func asksToOpen(isStale: Bool) -> Bool { isStale && pausedAt == nil && distance != nil }
    }
}
