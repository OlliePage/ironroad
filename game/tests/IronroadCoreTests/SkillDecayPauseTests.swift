import Foundation
import Testing

@testable import IronroadCore

private let epoch = Date(timeIntervalSince1970: 1_700_000_000)
private let secondsPerDay: Double = 86_400

// Independently verified UTC midnight instants (not derived from
// `SkillDecay.utcYear`/`effectiveIntervals` themselves), so the
// year-crossing tests below check this file's own maths against the real
// calendar rather than against itself.
private let start2023 = Date(timeIntervalSince1970: 1_672_531_200) // 2023-01-01T00:00:00Z
private let start2024 = Date(timeIntervalSince1970: 1_704_067_200) // 2024-01-01T00:00:00Z
private let start2025 = Date(timeIntervalSince1970: 1_735_689_600) // 2025-01-01T00:00:00Z

@Suite("Skill decay pause")
struct SkillDecayPauseTests {

    // MARK: - utcYear

    @Test("utcYear matches the real UTC calendar, including exactly at midnight")
    func utcYearMatchesCalendar() {
        #expect(SkillDecay.utcYear(of: start2024) == 2024)
        #expect(SkillDecay.utcYear(of: start2024.addingTimeInterval(-1)) == 2023)
        #expect(SkillDecay.utcYear(of: start2024.addingTimeInterval(1)) == 2024)
        #expect(SkillDecay.utcYear(of: start2025.addingTimeInterval(-1)) == 2024)
        #expect(SkillDecay.utcYear(of: epoch) == 2023)
    }

    // MARK: - effectiveIntervals: normalisation

    @Test("Overlapping raw intervals merge into one")
    func overlappingIntervalsMerge() {
        let raw = [
            SkillDecay.PauseInterval(start: epoch, end: epoch.addingTimeInterval(10 * secondsPerDay)),
            SkillDecay.PauseInterval(
                start: epoch.addingTimeInterval(5 * secondsPerDay),
                end: epoch.addingTimeInterval(15 * secondsPerDay)
            )
        ]
        let effective = SkillDecay.effectiveIntervals(raw, rules: .default, now: epoch.addingTimeInterval(30 * secondsPerDay))
        #expect(effective.count == 1)
        #expect(effective.first?.start == epoch)
        #expect(effective.first?.end == epoch.addingTimeInterval(15 * secondsPerDay))
    }

    @Test("An open interval is closed at now, not left open")
    func openIntervalClosesAtNow() {
        let now = epoch.addingTimeInterval(5 * secondsPerDay)
        let effective = SkillDecay.effectiveIntervals(
            [SkillDecay.PauseInterval(start: epoch, end: nil)], rules: .default, now: now
        )
        #expect(effective == [SkillDecay.PauseInterval(start: epoch, end: now)])
    }

    @Test("A raw interval starting after now is dropped entirely")
    func futureIntervalDropped() {
        let now = epoch
        let effective = SkillDecay.effectiveIntervals(
            [SkillDecay.PauseInterval(start: epoch.addingTimeInterval(secondsPerDay), end: nil)],
            rules: .default, now: now
        )
        #expect(effective.isEmpty)
    }

    @Test("A single interval longer than the allowance is truncated at exhaustion")
    func truncatesAtExhaustion() {
        let rules = SkillDecay.PauseRules(allowanceSecondsPerYear: 3 * secondsPerDay)
        let raw = [SkillDecay.PauseInterval(start: epoch, end: epoch.addingTimeInterval(10 * secondsPerDay))]
        let effective = SkillDecay.effectiveIntervals(raw, rules: rules, now: epoch.addingTimeInterval(10 * secondsPerDay))
        #expect(effective == [SkillDecay.PauseInterval(start: epoch, end: epoch.addingTimeInterval(3 * secondsPerDay))])
    }

    // MARK: - effectiveIntervals: the year boundary

    /// The spec's own worked row: "Pause started 20 December with 10 days
    /// left in the year's allowance: Runs to 30 December 00:00 UTC on the
    /// old allowance, then continues on the new year's 28 days." 18 of
    /// 2023's 28 days are already spent by an earlier pause, leaving 10;
    /// the new pause starts 20 December 2023 and is still open on 15
    /// January 2024 -- well inside 2024's untouched 28-day budget.
    @Test("A pause crossing the year boundary spends the old year's remainder, then the new year's own budget, leaving the gap between them unpaused")
    func yearBoundarySplitsWithAGap() {
        let dec20 = start2024.addingTimeInterval(-12 * secondsPerDay)
        let alreadyUsed = SkillDecay.PauseInterval(
            start: start2024.addingTimeInterval(-40 * secondsPerDay),
            end: start2024.addingTimeInterval(-22 * secondsPerDay) // 18 days, entirely in 2023
        )
        let openPause = SkillDecay.PauseInterval(start: dec20, end: nil)
        let now = start2024.addingTimeInterval(14 * secondsPerDay) // 2024-01-15T00:00:00Z

        let effective = SkillDecay.effectiveIntervals([alreadyUsed, openPause], rules: .default, now: now)

        #expect(effective == [
            alreadyUsed,
            SkillDecay.PauseInterval(start: dec20, end: start2024.addingTimeInterval(-2 * secondsPerDay)), // Dec 20 -> Dec 30
            SkillDecay.PauseInterval(start: start2024, end: now) // Jan 1 -> Jan 15
        ])
        #expect(SkillDecay.remainingAllowanceSeconds(in: effective, forYearContaining: start2023, rules: .default) == 0)
        #expect(
            SkillDecay.remainingAllowanceSeconds(in: effective, forYearContaining: now, rules: .default)
                == 28 * secondsPerDay - 14 * secondsPerDay
        )
    }

    @Test("A pause crossing the year boundary with no truncation on either side stays one continuous effective interval")
    func yearBoundaryUninterruptedStaysWhole() {
        let start = start2024.addingTimeInterval(-2 * secondsPerDay) // Dec 30
        let now = start2024.addingTimeInterval(2 * secondsPerDay) // Jan 3
        let effective = SkillDecay.effectiveIntervals(
            [SkillDecay.PauseInterval(start: start, end: nil)], rules: .default, now: now
        )
        #expect(effective == [SkillDecay.PauseInterval(start: start, end: now)])
    }

    /// The spec's own worked row: "Pause started with 3 days left, never
    /// ended by hand: Effective interval is exactly 3 days; decay resumes
    /// silently after that." 25 of the year's 28 days are already spent;
    /// the new open pause outlives its remaining 3 days by a wide margin.
    @Test("An open pause with 3 days of allowance left truncates to exactly 3 days")
    func threeDaysLeftTruncatesExactly() {
        let alreadyUsed = SkillDecay.PauseInterval(
            start: start2024.addingTimeInterval(10 * secondsPerDay),
            end: start2024.addingTimeInterval(35 * secondsPerDay) // 25 days
        )
        let newPauseStart = start2024.addingTimeInterval(60 * secondsPerDay)
        let openPause = SkillDecay.PauseInterval(start: newPauseStart, end: nil)
        let now = newPauseStart.addingTimeInterval(100 * secondsPerDay)

        let effective = SkillDecay.effectiveIntervals([alreadyUsed, openPause], rules: .default, now: now)

        #expect(effective == [
            alreadyUsed,
            SkillDecay.PauseInterval(start: newPauseStart, end: newPauseStart.addingTimeInterval(3 * secondsPerDay))
        ])
        #expect(SkillDecay.remainingAllowanceSeconds(in: effective, forYearContaining: now, rules: .default) == 0)
    }

    // MARK: - pausedSeconds

    @Test("pausedSeconds counts only the overlap, whether the window is inside, straddling or containing the interval")
    func pausedSecondsOverlap() {
        let interval = SkillDecay.PauseInterval(
            start: epoch.addingTimeInterval(2 * secondsPerDay), end: epoch.addingTimeInterval(8 * secondsPerDay)
        )
        // Straddles the interval's start: only the tail inside the window counts.
        #expect(
            SkillDecay.pausedSeconds(in: [interval], from: epoch, to: epoch.addingTimeInterval(5 * secondsPerDay))
                == 3 * secondsPerDay
        )
        // Contains the interval entirely.
        #expect(
            SkillDecay.pausedSeconds(in: [interval], from: epoch, to: epoch.addingTimeInterval(10 * secondsPerDay))
                == 6 * secondsPerDay
        )
        // Entirely outside the window: nothing.
        #expect(
            SkillDecay.pausedSeconds(
                in: [interval], from: epoch.addingTimeInterval(9 * secondsPerDay),
                to: epoch.addingTimeInterval(20 * secondsPerDay)
            ) == 0
        )
    }

    // MARK: - remainingAllowanceSeconds

    @Test("remainingAllowanceSeconds never goes negative even against an unclamped interval list")
    func remainingAllowanceNeverNegative() {
        let overused = SkillDecay.PauseInterval(
            start: start2024, end: start2024.addingTimeInterval(40 * secondsPerDay)
        )
        #expect(
            SkillDecay.remainingAllowanceSeconds(in: [overused], forYearContaining: start2024, rules: .default) == 0
        )
    }

    // MARK: - projection with pausedSeconds

    @Test("projection with pausedSeconds equals projection at the shifted instant")
    func projectionWithPausedSecondsMatchesShiftedInstant() {
        let rules = SkillDecay.Rules.default.lifting
        let peakXP = Double(LevelCurve.xp(forLevel: 50))
        let evaluatedAt = epoch.addingTimeInterval(60 * secondsPerDay)
        let paused = 15 * secondsPerDay

        let withPause = SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: evaluatedAt, rules: rules, pausedSeconds: paused
        )
        let atShiftedInstant = SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: evaluatedAt.addingTimeInterval(-paused), rules: rules
        )
        #expect(withPause == atShiftedInstant)
    }

    @Test("Non-finite or negative pausedSeconds is treated as zero, never as reversed decay")
    func invalidPausedSecondsTreatedAsZero() {
        let rules = SkillDecay.Rules.default.lifting
        let peakXP = Double(LevelCurve.xp(forLevel: 50))
        let evaluatedAt = epoch.addingTimeInterval(60 * secondsPerDay)
        let unpaused = SkillDecay.projection(peakXP: peakXP, lastFedAt: epoch, evaluatedAt: evaluatedAt, rules: rules)
        #expect(
            SkillDecay.projection(
                peakXP: peakXP, lastFedAt: epoch, evaluatedAt: evaluatedAt, rules: rules, pausedSeconds: -100
            ) == unpaused
        )
        #expect(
            SkillDecay.projection(
                peakXP: peakXP, lastFedAt: epoch, evaluatedAt: evaluatedAt, rules: rules,
                pausedSeconds: .nan
            ) == unpaused
        )
    }

    /// The spec's own worked rows: "Lifting skill, last fed day 0, paused
    /// days 10-20, evaluated day 30: effective elapsed 20 days, still
    /// inside the 21-day grace, nothing removed" and "Same, evaluated day
    /// 40: effective elapsed 30 days, 9 days past grace, exactly what an
    /// unpaused skill shows at day 30" -- pinned to the second via the
    /// real pipeline (`effectiveIntervals` + `pausedSeconds`), not a
    /// hand-supplied `pausedSeconds` figure.
    @Test("The numbers table's lifting pause row holds exactly, to the second")
    func specNumbersTableLiftingRow() {
        let rules = SkillDecay.Rules.default.lifting
        let peakXP = Double(LevelCurve.xp(forLevel: 50))
        let raw = [SkillDecay.PauseInterval(
            start: epoch.addingTimeInterval(10 * secondsPerDay), end: epoch.addingTimeInterval(20 * secondsPerDay)
        )]

        let day30 = epoch.addingTimeInterval(30 * secondsPerDay)
        let effectiveAtDay30 = SkillDecay.effectiveIntervals(raw, rules: .default, now: day30)
        let pausedAtDay30 = SkillDecay.pausedSeconds(in: effectiveAtDay30, from: epoch, to: day30)
        #expect(pausedAtDay30 == 10 * secondsPerDay)
        let projectionDay30 = SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: day30, rules: rules, pausedSeconds: pausedAtDay30
        )
        #expect(projectionDay30 == peakXP) // still inside grace: nothing removed

        let day40 = epoch.addingTimeInterval(40 * secondsPerDay)
        let effectiveAtDay40 = SkillDecay.effectiveIntervals(raw, rules: .default, now: day40)
        let pausedAtDay40 = SkillDecay.pausedSeconds(in: effectiveAtDay40, from: epoch, to: day40)
        #expect(pausedAtDay40 == 10 * secondsPerDay)
        let projectionDay40 = SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: day40, rules: rules, pausedSeconds: pausedAtDay40
        )
        // Exactly what an unpaused skill shows at day 30 (40 - 10 paused days).
        let unpausedDay30 = SkillDecay.projection(peakXP: peakXP, lastFedAt: epoch, evaluatedAt: day30, rules: rules)
        #expect(projectionDay40 == unpausedDay30)
    }

    // MARK: - Path independence

    @Test("Path independence survives a pause in the middle: one evaluation at day 40 matches a day-by-day fold")
    func pathIndependenceWithPauseInTheMiddle() {
        let rules = SkillDecay.Rules.default.lifting
        let peakXP = Double(LevelCurve.xp(forLevel: 50))
        let raw = [SkillDecay.PauseInterval(
            start: epoch.addingTimeInterval(10 * secondsPerDay), end: epoch.addingTimeInterval(20 * secondsPerDay)
        )]
        let day40 = epoch.addingTimeInterval(40 * secondsPerDay)

        let effectiveAtDay40 = SkillDecay.effectiveIntervals(raw, rules: .default, now: day40)
        let pausedThroughDay40 = SkillDecay.pausedSeconds(in: effectiveAtDay40, from: epoch, to: day40)
        let onceProjection = SkillDecay.projection(
            peakXP: peakXP, lastFedAt: epoch, evaluatedAt: day40, rules: rules, pausedSeconds: pausedThroughDay40
        )

        var decayedSoFar = 0.0
        for day in 1...40 {
            let checkpoint = epoch.addingTimeInterval(Double(day) * secondsPerDay)
            let effective = SkillDecay.effectiveIntervals(raw, rules: .default, now: checkpoint)
            let paused = SkillDecay.pausedSeconds(in: effective, from: epoch, to: checkpoint)
            let currentTotal = max(0, peakXP - decayedSoFar)
            let amount = SkillDecay.amountToRemove(
                currentTotal: currentTotal, peakXP: peakXP, lastFedAt: epoch,
                evaluatedAt: checkpoint, rules: rules, pausedSeconds: paused
            )
            decayedSoFar += amount
        }
        let dayByDayProjection = peakXP - decayedSoFar

        #expect(abs(onceProjection - dayByDayProjection) < 0.001)
    }
}
