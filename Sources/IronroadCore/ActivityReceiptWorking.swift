import Foundation

/// One figure an activity's recording measured: "Distance", "15.32 km".
public struct ActivityReceiptFact: Equatable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case time, totalTime, distance, averageSpeed, averagePace, averagePower
    }

    public let kind: Kind
    public let value: String

    public var id: Kind { kind }

    public var label: String {
        switch kind {
        case .time: ActivityReceiptCopy.time.message
        case .totalTime: ActivityReceiptCopy.totalTime.message
        case .distance: ActivityReceiptCopy.distance.message
        case .averageSpeed: ActivityReceiptCopy.averageSpeed.message
        case .averagePace: ActivityReceiptCopy.averagePace.message
        case .averagePower: ActivityReceiptCopy.averagePower.message
        }
    }
}

/// One skill's row on a receipt: the XP its tile shows, and how much of that
/// was muscle memory.
public struct ActivityReceiptCredit: Equatable, Identifiable, Sendable {
    public let skill: String
    public let displayName: String
    public let xp: Double
    /// Whole XP, rounded with the earned part so the two add up to the row.
    public let muscleMemoryXP: Int

    public var id: String { skill }
}

/// The sum behind an activity's XP as a receipt prints it, line by line.
public struct ActivityXPWorking: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public let text: String
        /// The whole XP the sum has reached, or that a skill took from it. Nil
        /// for a line with no XP of its own.
        public let xp: Int?
    }

    /// From what was measured to the XP every skill shares in.
    public let steps: [Line]
    /// What each skill took from that. These add up to exactly `total`.
    public let credits: [Line]
    public let total: Int
    public let notes: [String]
}

extension ActivityReceiptPayload {
    /// What the recording measured, in the order a receipt lists it.
    public var facts: [ActivityReceiptFact] {
        guard let measurements else { return [] }
        let active = readable(measurements.activeSeconds)
        let elapsed = readable(measurements.elapsedSeconds)
        let distance = readable(measurements.distanceMetres)

        var facts: [ActivityReceiptFact] = []
        if let time = active ?? elapsed {
            facts.append(.init(kind: .time, value: DiaryFormat.clock(seconds: time)))
        }
        // Moving time leaves pauses out, so only a real stop is worth a line.
        if let active, let elapsed, elapsed - active >= 60 {
            facts.append(.init(kind: .totalTime, value: DiaryFormat.clock(seconds: elapsed)))
        }
        if let distance {
            facts.append(.init(kind: .distance, value: activity.distanceText(distance)))
        }
        if let distance, let active, let average = activity.speedText(distance / active) {
            facts.append(.init(kind: activity == .cycling ? .averageSpeed : .averagePace, value: average))
        }
        if let watts = readable(measurements.averageWatts) {
            facts.append(.init(kind: .averagePower, value: wattsText(watts)))
        }
        return facts
    }

    /// The facts on one line, for the Watch.
    public var factsLine: String? {
        let values = facts.filter { $0.kind != .totalTime }.map(\.value)
        return values.isEmpty ? nil : values.joined(separator: " · ")
    }

    /// The skill rows. `bonus` is the muscle memory of the tiles above the
    /// receipt; nil under a Hevy exercise, whose tiles leave it out.
    public func credits(bonus: [WorkoutXPAttributionPayload]?) -> [ActivityReceiptCredit] {
        let tiles = WorkoutSkillTileFigure.figures(attributions: credited, bonus: bonus)
        return zip(credited, tiles).map { earned, tile in
            let xp = tile.attribution.xp
            let parts = wholes([earned.xp, xp - earned.xp], addingTo: xp)
            return ActivityReceiptCredit(
                skill: earned.skill, displayName: earned.displayName, xp: xp, muscleMemoryXP: parts?[1] ?? 0)
        }
    }

    /// The sum behind those rows. Nil without one, and whenever it would not
    /// come to exactly the XP on them.
    public func working(bonus: [WorkoutXPAttributionPayload]?) -> ActivityXPWorking? {
        guard let basis, basis.multipliesOut, let paid = paidSkills(basis, bonus: bonus),
              let steps = steps(basis) else { return nil }
        // The same addition as the screen's headline.
        let headline = credited.reduce(0) { $0 + $1.xp }
            + WorkoutSkillTileFigure.bonusXP(attributions: credited, bonus: bonus)
        guard let total = whole(headline), let shares = wholes(paid.map(\.row.xp), addingTo: headline) else { return nil }

        var credits: [ActivityXPWorking.Line] = []
        for (skill, share) in zip(paid, shares) {
            let memory = bonus == nil ? 0 : skill.line.muscleMemoryXP
            guard let parts = wholes([skill.line.earnedXP, memory], addingTo: Double(share)) else { return nil }
            credits.append(.init(text: creditText(skill.line, name: skill.row.displayName, in: basis), xp: parts[0]))
            if parts[1] > 0 {
                credits.append(.init(text: ActivityReceiptCopy.rememberedLine(skill: skill.row.displayName), xp: parts[1]))
            }
        }
        return ActivityXPWorking(steps: steps, credits: credits, total: total, notes: notes(basis))
    }

    // MARK: - The sum's lines

    /// Each line of the sum beside its row, or nil unless the two hold exactly
    /// the same skills and the same XP.
    private func paidSkills(
        _ basis: ActivityXPBasisPayload, bonus: [WorkoutXPAttributionPayload]?
    ) -> [(line: ActivitySkillXPBasisPayload, row: ActivityReceiptCredit)]? {
        let rows = credits(bonus: bonus)
        let paid = basis.skills.compactMap { line in
            rows.first { $0.skill == line.skill }.map { (line: line, row: $0) }
        }
        guard paid.count == basis.skills.count, paid.count == rows.count,
              Set(paid.map(\.row.skill)).count == rows.count else { return nil }
        let agree = paid.allSatisfy { line, row in
            let memory = bonus == nil ? 0 : line.muscleMemoryXP
            return SkillSetLedgerResolver.reconciles(line.earnedXP + memory, row.xp)
        }
        return agree ? paid : nil
    }

    /// From what was measured to the XP every skill shares in.
    private func steps(_ basis: ActivityXPBasisPayload) -> [ActivityXPWorking.Line]? {
        guard var lines = pricing(basis) else { return nil }
        let comeback = basis.comebackMultiplier ?? 1
        let afterWeekend = basis.baseXP * basis.weekendMultiplier
        lines += step(SessionBonus.Kind.weekend.name, times: basis.weekendMultiplier, makes: afterWeekend)
        lines += step(SessionBonus.Kind.comeback.name, times: comeback, makes: afterWeekend * comeback)
        lines += step(ActivityReceiptCopy.energyMultiplier.message, times: basis.energyMultiplier, makes: basis.baseXP * basis.scale)
        return lines
    }

    private func pricing(_ basis: ActivityXPBasisPayload) -> [ActivityXPWorking.Line]? {
        switch method {
        case .performanceDistance:
            guard let distance = readable(measurements?.distanceMetres), let active = readable(measurements?.activeSeconds),
                  let reference = basis.referenceSpeedMetresPerSecond, let minutes = basis.creditedMinutes,
                  let measured = basis.measuredPaceFactor, let factor = basis.paceFactor,
                  let referenceText = activity.speedText(reference), let average = activity.speedText(distance / active),
                  let limit = activity.speedText(reference * factor), let rate = rateLine(basis) else { return nil }
            let takes = ActivityReceiptCopy.minutesAtReference(
                distance: activity.distanceText(distance), reference: referenceText, minutes: minutesText(minutes))
            let reason = if measured > factor {
                ActivityReceiptCopy.fullSpeedBonus(from: limit)
            } else if measured < factor {
                ActivityReceiptCopy.lowestSpeedRate(from: limit)
            } else if factor > 1 {
                ActivityReceiptCopy.speedBonus(average: average)
            } else {
                ActivityReceiptCopy.slowerThanReference(average: average)
            }
            let start: [ActivityXPWorking.Line] = [.init(text: takes, xp: nil), rate]
            return start + step(reason, times: factor, makes: basis.baseXP)
        case .performancePower:
            guard let watts = readable(measurements?.averageWatts), let reference = basis.referenceWatts,
                  let measured = basis.measuredPaceFactor, let factor = basis.paceFactor,
                  let rate = rateLine(basis) else { return nil }
            // The factor is the two-thirds power of the watts over the reference.
            let limit = wattsText(reference * pow(factor, 1.5))
            let reason = if measured > factor {
                ActivityReceiptCopy.fullPowerBonus(from: limit)
            } else if measured < factor {
                ActivityReceiptCopy.lowestPowerRate(from: limit)
            } else {
                ActivityReceiptCopy.powerAgainstReference(average: wattsText(watts), reference: wattsText(reference))
            }
            return [rate] + step(reason, times: factor, makes: basis.baseXP)
        case .durationEstimate:
            guard let share = basis.estimateShare, let rate = rateLine(basis) else { return nil }
            return [rate, .init(text: ActivityReceiptCopy.timeAlone(percent: percentText(share)), xp: whole(basis.baseXP))]
        case .heartRateFallback:
            return [.init(text: ActivityReceiptCopy.fromHeartRate.message, xp: whole(basis.baseXP))]
        case .flexibilityMinutes:
            return [.init(text: ActivityReceiptCopy.flexibilityCurve.message, xp: whole(basis.baseXP))]
        case .insufficientEvidence, .invalid:
            return nil
        }
    }

    private func rateLine(_ basis: ActivityXPBasisPayload) -> ActivityXPWorking.Line? {
        guard let rate = basis.minuteXP, let minutes = basis.creditedMinutes else { return nil }
        let text = ActivityReceiptCopy.minuteRate(
            minutes: minutesText(minutes), xp: DiaryFormat.trimmed(rate, maximumDecimals: 2))
        return .init(text: text, xp: whole(rate * minutes))
    }

    /// No line at all for a multiplier that reads as 1.
    private func step(_ reason: String, times multiplier: Double, makes xp: Double) -> [ActivityXPWorking.Line] {
        let figure = multiplierText(multiplier)
        guard figure != "1" else { return [] }
        return [.init(text: ActivityReceiptCopy.multiplied(reason, by: figure), xp: whole(xp))]
    }

    private func creditText(_ line: ActivitySkillXPBasisPayload, name: String, in basis: ActivityXPBasisPayload) -> String {
        let percent = percentText(line.share)
        let share = percent == "100%"
            ? ActivityReceiptCopy.wholeShare(skill: name)
            : ActivityReceiptCopy.partShare(skill: name, percent: percent, xp: XPFormat.whole(line.baseXP * basis.scale))
        let took = gearText(line).map { ActivityReceiptCopy.multiplied(share, byGear: $0) } ?? share
        guard let level = line.levelBefore else { return took }
        let atLevel = ActivityReceiptCopy.multiplied(took, by: multiplierText(line.levelMultiplier), forLevel: level)
        return neglectText(line).map { ActivityReceiptCopy.multiplied(atLevel, byNeglectBonus: $0) } ?? atLevel
    }

    /// Nil for a skill that no worn gear raised.
    private func gearText(_ line: ActivitySkillXPBasisPayload) -> String? {
        line.gearMultiplier.map(multiplierText).flatMap { $0 == "1" ? nil : $0 }
    }

    /// Nil for a skill that is not catching up, and for a bonus that reads as 1.
    private func neglectText(_ line: ActivitySkillXPBasisPayload) -> String? {
        line.neglectMultiplier.map(multiplierText).flatMap { $0 == "1" ? nil : $0 }
    }

    private func notes(_ basis: ActivityXPBasisPayload) -> [String] {
        let founder = sources.first { $0.state == .founding || $0.state == .separated }
        var notes: [ActivityReceiptCopy] = []
        if basis.skills.contains(where: { $0.levelBefore != nil }) { notes.append(.levelsHeldBefore) }
        if basis.skills.contains(where: { neglectText($0) != nil }) { notes.append(.neglectBonus) }
        if basis.skills.contains(where: { gearText($0) != nil }) { notes.append(.gearWornThen) }
        if founder?.source == .health { notes.append(.energyLeavesHealthAlone) }
        notes.append(.figuresRounded)
        return notes.map(\.message)
    }
}

// MARK: - Figures

/// A measurement a receipt can print: more than nothing, and not so large it
/// can only be a fault.
private func readable(_ value: Double?) -> Double? {
    value.flatMap { $0 > 0 && $0 < 1e9 ? $0 : nil }
}

private func whole(_ value: Double) -> Int? { Int(exactly: value.rounded(.toNearestOrEven)) }

/// `values` as whole XP that adds up to `total` as a screen rounds it.
private func wholes(_ values: [Double], addingTo total: Double) -> [Int]? {
    guard let target = whole(total), values.allSatisfy({ whole($0) != nil }) else { return nil }
    return WorkoutSkillXPSources.apportion(values, to: target)
}

private func minutesText(_ minutes: Double) -> String {
    let figure = DiaryFormat.trimmed(minutes, maximumDecimals: 2)
    return figure == "1" ? "1 minute" : "\(figure) minutes"
}

private func multiplierText(_ multiplier: Double) -> String { DiaryFormat.trimmed(multiplier, maximumDecimals: 3) }

private func percentText(_ share: Double) -> String { DiaryFormat.trimmed(share * 100, maximumDecimals: 1) + "%" }

private func wattsText(_ watts: Double) -> String { DiaryFormat.count(watts) + " W" }

/// Each activity's distance and speed the way they are usually given.
private extension ActivityType {
    func distanceText(_ metres: Double) -> String {
        switch self {
        case .rowing, .swimming: DiaryFormat.metres(metres)
        default: DiaryFormat.distance(metres: metres)
        }
    }

    /// Nil for an activity the rules set no reference speed for.
    func speedText(_ metresPerSecond: Double) -> String? {
        switch self {
        case .cycling: DiaryFormat.trimmed(metresPerSecond * 3.6, maximumDecimals: 1) + " km/h"
        case .running, .walking, .hiking: paceText(metresPerSecond, metres: 1_000, per: "km")
        case .rowing: paceText(metresPerSecond, metres: 500, per: "500 m")
        case .swimming: paceText(metresPerSecond, metres: 100, per: "100 m")
        default: nil
        }
    }

    private func paceText(_ metresPerSecond: Double, metres: Double, per unit: String) -> String? {
        readable(metres / metresPerSecond).map { "\(DiaryFormat.clock(seconds: $0)) per \(unit)" }
    }
}
