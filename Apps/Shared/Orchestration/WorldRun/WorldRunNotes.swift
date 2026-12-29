import Foundation

/// What is written down while a run goes on. It is told what happens and when,
/// in seconds of one clock, and works out what a limit is held against.
struct WorldRunNotes: Sendable {
    private(set) var record: WorldRunRecord
    private let begunAt: Double

    private struct Open {
        let part: WorldRunPlan.Part
        let at: Double
        /// How many readings there were before it. By their time the last of the part before could be this one's too.
        let readingsBefore: Int
        var frames = WorldRunFrames()
        var firstSeenAt: Double?
        var isLowPower: Bool
    }

    private var open: Open?
    private var fifteen: [Double] = []
    private var back: Double?
    /// What the system said it was at its highest before the run, which the run did not do.
    private let highestBeforeMB: Double

    init(_ record: WorldRunRecord, at now: Double, highestMemoryMB: Double) {
        self.record = record
        begunAt = now
        highestBeforeMB = highestMemoryMB
    }

    // MARK: Parts

    mutating func begin(_ part: WorldRunPlan.Part, at now: Double, isLowPower: Bool) {
        open = Open(part: part, at: now, readingsBefore: record.moments.count, isLowPower: isLowPower)
    }

    mutating func drawn(at now: Double, isSeen: Bool) {
        guard open != nil else { return }
        if isSeen, open?.firstSeenAt == nil { open?.firstSeenAt = now }
        if isSeen, let back {
            record.absence?.firstPictureMS = WorldRunPace.tidy((now - back) * 1_000)
            self.back = nil
        }
        open?.frames.drawn(at: now, isSeen: isSeen)
    }

    /// `played` is how long it was in front of somebody.
    mutating func end(at now: Double, played: Double) {
        guard let open else { return }
        self.open = nil
        let since = open.at - begunAt
        let during = record.moments.dropFirst(open.readingsBefore)
        let road = during.compactMap(\.ease)
        record.parts.append(WorldRunRecord.Part(
            round: open.part.round, place: open.part.place, light: open.part.light, purpose: open.part.purpose,
            at: WorldRunPace.tidy(since), seconds: WorldRunPace.tidy(played),
            readySeconds: open.firstSeenAt.map { WorldRunPace.tidy($0 - open.at) }, pace: WorldRunPace(gaps: open.frames.gaps),
            longestDarkMS: open.frames.darks.max().map { WorldRunPace.tidy($0 * 1_000) },
            highestMemoryMB: during.map(\.memoryMB).max(), memoryAtEndMB: during.last?.memoryMB,
            heatAtEnd: during.last?.heat, isLowPower: open.isLowPower,
            simplerPercent: road.isEmpty ? nil : WorldRunPace.tidy(Double(road.count(where: { $0 != .whole })) / Double(road.count) * 100)))
        if open.firstSeenAt == nil { fault("the \(open.part.place.rawValue) of round \(open.part.round) never showed") }
        if open.part.purpose == .fifteenMinutes {
            fifteen += open.frames.gaps
            // Rounded once, at the end: a little off each part would come to less than fifteen.
            record.minutes += played / 60
        }
    }

    // MARK: What happens in them

    mutating func note(_ moment: WorldRunRecord.Moment) {
        record.moments.append(moment)
        // Turned off halfway, it was not a part in Low Power Mode.
        if !moment.isLowPower { open?.isLowPower = false }
    }

    mutating func ready(_ name: String, seconds: Double) {
        let took = WorldRunPace.tidy(seconds * 1_000)
        if let index = record.loads.firstIndex(where: { $0.name == name }) {
            record.loads[index].times += 1
            record.loads[index].slowestMS = max(record.loads[index].slowestMS, took)
            record.loads[index].totalMS = WorldRunPace.tidy(record.loads[index].totalMS + took)
        } else {
            record.loads.append(.init(name: name, times: 1, slowestMS: took, totalMS: took))
        }
    }

    mutating func fault(_ words: String) {
        if !record.faults.contains(words) { record.faults.append(words) }
    }

    mutating func memoryWarning() { record.memoryWarnings += 1 }
    mutating func battery(_ battery: WorldRunRecord.Battery) { record.battery = battery }
    mutating func sized(_ points: [Int]) { record.scene.worldPoints = points }

    /// Something else is in front for a moment, such as Control Centre.
    mutating func paused() { open?.frames.pause() }

    /// The app is no longer on the screen.
    mutating func left() {
        paused()
        if open?.part.purpose == .fifteenMinutes { record.wasLeft = true }
    }

    /// And is again, having been away. What came before is not part of coming back.
    mutating func returned(at now: Double, away: Double) {
        guard open?.part.purpose == .comingBack else { return }
        record.absence = .init(awaySeconds: WorldRunPace.tidy(away))
        open?.frames = WorldRunFrames()
        back = now
    }

    // MARK: What a limit is held against

    /// Everything so far, each number under the name its limit has. One that
    /// was not measured is left out, and so passes nothing.
    func summed(highestMemoryMB: Double, isFinished: Bool) -> WorldRunRecord {
        var record = self.record
        record.isFinished = isFinished
        record.minutes = WorldRunPace.tidy(record.minutes)
        record.loads.sort { $0.slowestMS > $1.slowestMS }
        record.measured = measured(highestMemoryMB: highestMemoryMB).mapValues(WorldRunPace.tidy)
        return record
    }

    private func measured(highestMemoryMB: Double) -> [String: Double] {
        var found: [String: Double] = [:]
        let played = record.parts.filter { $0.purpose == .fifteenMinutes }
        func most(_ parts: [WorldRunRecord.Part], _ number: (WorldRunRecord.Part) -> Double?) -> Double? {
            parts.compactMap(number).max()
        }

        if let pace = WorldRunPace(gaps: fifteen) {
            found["median_frame_ms"] = pace.medianMS
            found["worst_percent_frame_ms"] = pace.worstPercentMS
            found["dropped_percent"] = pace.droppedPercent
            found["late_ms_per_second"] = pace.lateMSPerSecond
            found["longest_stop_ms"] = pace.longestMS
        }
        let last = played.filter { $0.round == played.map(\.round).max() }
        found["last_round_late_ms_per_second"] = most(last) { $0.pace?.lateMSPerSecond }
        found["longest_dark_ms"] = most(played) { $0.longestDarkMS }

        if !record.moments.isEmpty {
            // Between two readings it may have gone higher, and the system knows.
            let read = record.moments.map(\.memoryMB).max() ?? 0
            found["highest_memory_mb"] = highestMemoryMB > highestBeforeMB ? max(read, highestMemoryMB) : read
            found["memory_left_percent"] = record.moments.filter { $0.memoryLeftMB > 0 }
                .map { $0.memoryLeftMB / ($0.memoryLeftMB + $0.memoryMB) * 100 }.min()
            found["memory_warnings"] = Double(record.memoryWarnings)
            found["hottest"] = record.moments.map { Double($0.heat.rawValue) }.max()
            found["faults"] = Double(record.faults.count)
        }
        // The same place, two rounds in and at the end: by then all there is to load has been.
        let ends = played.filter { $0.place == .road && $0.light == .night }.compactMap { part in part.memoryAtEndMB.map { (part.round, $0) } }
        if let settled = ends.first(where: { $0.0 == 2 }), let end = ends.last, end.0 > 2 {
            found["memory_growth_mb"] = end.1 - settled.1
        }

        found["first_road_ready_ms"] = played.first?.readySeconds.map { $0 * 1_000 }
        found["place_ready_ms"] = most(Array(played.dropFirst())) { $0.readySeconds.map { $0 * 1_000 } }
        found["slowest_load_ms"] = record.loads.map(\.slowestMS).max()

        if let battery = record.battery, let end = battery.atEnd, let minutes = battery.minutes, minutes > 0 {
            found["battery_percent_per_hour"] = Double(battery.atStart - end) / minutes * 60
        }

        let saving = record.parts.filter { $0.purpose == .lowPower && $0.isLowPower }
        found["low_power_median_frame_ms"] = most(saving) { $0.pace?.medianMS }
        found["low_power_late_ms_per_second"] = most(saving) { $0.pace?.lateMSPerSecond }

        found["low_power_simpler_percent"] = saving.compactMap(\.simplerPercent).min()

        found["return_first_picture_ms"] = record.absence?.firstPictureMS
        found["return_late_ms_per_second"] = most(record.parts.filter { $0.purpose == .comingBack }) {
            record.absence == nil ? nil : $0.pace?.lateMSPerSecond
        }
        return found
    }
}
