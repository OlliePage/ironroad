import Foundation
import IronroadCore

/// The Phase 1 comparison report for Ollie's sign-off
/// (`docs/superpowers/plans/2026-09-22-activity-scoring-phase1-calibration.md`,
/// task T4). Deterministic Markdown: no dates, no clock reads, no machine
/// paths, stable ordering everywhere a `Dictionary` would otherwise iterate
/// arbitrarily, and every number passed through one of the fixed formatters
/// below so two renders — on this machine or another — are byte-identical.
/// `render()` never mutates anything and never reads a file; every fixture
/// and schedule is declared here, and every figure is recomputed from
/// `ActivityCandidate` and `ScoringVersion.v5` rather than pasted in.
public enum ActivityCalibrationReport {

    public static func render() throws -> String {
        let sections: [String] = [
            renderTitleAndPurpose(),
            "## How a reference minute is priced\n\n" + renderReferenceMinutePricing(),
            "## Every fixture\n\n" + renderFixtures(),
            "## Invariants\n\n" + renderInvariants(),
            "## Parity with lifting\n\n" + (try renderParity()),
            "## Weekly progression\n\n" + renderWeeklyProgression(),
            "## Proposed constants\n\n" + renderProposedConstants(),
            "## Questions for sign-off\n\n" + renderQuestions()
        ]
        return sections.joined(separator: "\n\n") + "\n"
    }

    // MARK: - Formatting

    private static func fmt1(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    /// Two decimal places, used only for the researched share constants
    /// (active-time shares, muscle/opposite-cardio shares): `sources.md`
    /// cites these to the hundredth (0.28, 0.31, 0.42), and 1 dp would
    /// collapse tennis and badminton's shares to the same indistinguishable
    /// "0.3".
    private static func fmt2(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    private static func paceString(speedMetresPerSecond: Double, perMetres: Double) -> String {
        let totalSeconds = perMetres / speedMetresPerSecond
        let wholeSeconds = Int(totalSeconds.rounded())
        return String(format: "%d:%02d", wholeSeconds / 60, wholeSeconds % 60)
    }

    private static let skillOrder: [Skill: Int] = Dictionary(
        uniqueKeysWithValues: Skill.allCases.enumerated().map { ($1, $0) }
    )

    /// Groups skills that earned the same (rounded) share so the allocation
    /// reads "Back/Hamstrings/Core 288.8 each" rather than three near-
    /// identical lines, and orders groups by descending value so the cardio
    /// skill's larger share leads.
    private static func formatSkillAllocation(_ shares: [Skill: Double]) -> String {
        guard !shares.isEmpty else { return "—" }
        var groups: [Double: [Skill]] = [:]
        for (skill, value) in shares {
            let rounded = (value * 10).rounded() / 10
            groups[rounded, default: []].append(skill)
        }
        let parts = groups.keys.sorted(by: >).map { value -> String in
            let skills = groups[value]!.sorted { skillOrder[$0]! < skillOrder[$1]! }
            let names = skills.map(\.displayName).joined(separator: "/")
            return skills.count > 1 ? "\(names) \(fmt1(value)) each" : "\(names) \(fmt1(value))"
        }
        return parts.joined(separator: "; ")
    }

    private static func methodLabel(_ method: ActivityCandidate.Method) -> String {
        switch method {
        case .performanceDistance: "Performance (distance)"
        case .performancePower: "Performance (power)"
        case .heartRateFallback: "Heart-rate fallback"
        case .durationEstimate: "Duration estimate"
        case .flexibilityMinutes: "Flexibility minutes"
        case .unsupported: "Unsupported"
        case .insufficientEvidence: "Insufficient evidence"
        case .invalid: "Invalid"
        }
    }

    private static func activityDisplayName(_ type: ActivityCandidate.ActivityType) -> String {
        switch type {
        case .rowing: "Rowing machine"
        case .running: "Running"
        case .walking: "Walking"
        case .hiking: "Hiking"
        case .swimming: "Swimming"
        case .cycling: "Cycling"
        case .elliptical: "Elliptical"
        case .stairClimbing: "Stair climbing"
        case .intervals: "HIIT / intervals"
        case .crossTraining: "Cross training"
        case .mixedCardio: "Mixed cardio class"
        case .jumpRope: "Jump rope"
        case .tennis: "Tennis"
        case .badminton: "Badminton"
        case .golf: "Golf"
        case .pilates: "Pilates"
        case .yoga: "Yoga"
        case .unknown(let raw): "Unknown (\(raw))"
        }
    }

    // MARK: - Title and purpose

    private static func renderTitleAndPurpose() -> String {
        """
        # Activity scoring calibration report

        This report calibrates the Phase 1 candidate scorer for source-agnostic \
        activity XP, produced for Ollie's sign-off before any production scoring \
        changes are made. It is offline calibration only: nothing here changes \
        live XP, `ScoringVersion.current` stays v5, and nothing under \
        `Sources/IronroadCore`, `Sources/IronroadServer`, \
        `Sources/IronroadPersistence`, `Sources/HevyKit` or `Apps/` has moved.

        The parent plan's two single-rate anchors — a flat rate per reference \
        minute applied to every activity alike — were withdrawn on 22 September \
        2026, evening, after the report showed a single rate makes a 5 km \
        brisk walk out-earn a 5 km run. Ollie's replacement rule weights each \
        activity's reference minute by how hard that activity actually is: its \
        Compendium MET at the reference pace, converted through the same \
        MET → %heart-rate-reserve → v5 band → points path today's heart-rate \
        scoring already uses, scaled by v5's `mepScale`. A reference minute \
        now pays exactly what a minute of heart-rate cardio at that intensity \
        already pays; decision 39's parity with lifting is demonstrated per \
        activity below rather than chosen between two anchors, and there is \
        one candidate constant set, `ActivityCandidate.Constants.candidate`.

        Every figure below is base XP — the amount before the level multiplier \
        `P` is applied — unless a figure is explicitly labelled "earned", in \
        which case `P` has already been applied at the level stated beside it. \
        The candidate is built exactly to the 22 September decisions recorded \
        in the parent plan, and every constant it scores with is listed with \
        its source in the proposed-constants table below.
        """
    }

    // MARK: - How a reference minute is priced

    /// The activities priced by `metAtReferencePace`/`metAtReferencePower`,
    /// in the order the report lists them. Cycling appears twice: outdoor
    /// speed and stationary power are different Compendium categories with
    /// different METs (sources.md §7), so cycling alone earns two rows.
    private struct PricedReference: Sendable {
        let label: String
        let paceLabel: String
        let met: Double
        let activityType: ActivityCandidate.ActivityType
        /// `true` reads `referenceMinuteXPForPower`, `false` reads
        /// `referenceMinuteXP` — a flag rather than a stored closure so this
        /// table stays a plain `Sendable` value.
        let usesPowerRate: Bool
    }

    private static let pricedReferences: [PricedReference] = [
        PricedReference(label: "Rowing machine", paceLabel: "2:30/500 m", met: 7.5, activityType: .rowing, usesPowerRate: false),
        PricedReference(label: "Running", paceLabel: "6:00/km", met: 9.3, activityType: .running, usesPowerRate: false),
        PricedReference(label: "Walking", paceLabel: "5.6 km/h", met: 4.8, activityType: .walking, usesPowerRate: false),
        PricedReference(label: "Hiking", paceLabel: "5.0 km/h flat-equivalent", met: 6.0, activityType: .hiking, usesPowerRate: false),
        PricedReference(label: "Swimming", paceLabel: "2:00/100 m", met: 8.0, activityType: .swimming, usesPowerRate: false),
        PricedReference(label: "Cycling (outdoor speed)", paceLabel: "25 km/h", met: 10.0, activityType: .cycling, usesPowerRate: false),
        PricedReference(label: "Cycling (stationary power)", paceLabel: "150 W", met: 8.0, activityType: .cycling, usesPowerRate: true)
    ]

    private static func rate(for reference: PricedReference, constants: ActivityCandidate.Constants) -> Double {
        guard let entry = constants.registry[reference.activityType] else { return 0 }
        let value = reference.usesPowerRate
            ? entry.referenceMinuteXPForPower(constants: constants)
            : entry.referenceMinuteXP(constants: constants)
        return value ?? 0
    }

    private static func renderReferenceMinutePricing() -> String {
        let candidate = ActivityCandidate.Constants.candidate
        var lines = [
            "| Activity | Reference pace | MET | %HRR | v5 band | Points/min | XP per reference minute |",
            "|---|---|---|---|---|---|---|"
        ]
        for reference in pricedReferences {
            let percentHRR = min(max((reference.met - 1) / (candidate.assumedMaximalMET - 1) * 100, 0), 100)
            let band = CardioXP.band(atIntensityPercent: percentHRR, constants: candidate.hrPath)
            let points = CardioXP.pointsPerMinute(atIntensityPercent: percentHRR, constants: candidate.hrPath)
            let rate = rate(for: reference, constants: candidate)
            lines.append("| \(reference.label) | \(reference.paceLabel) | \(fmt1(reference.met)) | \(fmt1(percentHRR))% | \(band) | \(fmt1(points)) | \(fmt1(rate)) |")
        }
        lines.append("")
        lines.append("Each rate is exactly what today's heart-rate scoring already pays for a minute at that activity's typical intensity: the same MET → %HRR → v5 band → points conversion the duration-estimate method uses, scaled by `ScoringVersion.v5.cardio.mepScale` (35). Decision 39's balance between cardio and lifting therefore holds by construction rather than by choosing between two anchors — the \"Parity with lifting\" section below demonstrates it per activity.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Every fixture

    private struct NamedFixture {
        let name: String
        let evidence: ActivityCandidate.Evidence
    }

    private static let tennisWatchHeartRateReference = CardioXP.HeartRateReference(
        maximumHeartRate: 190, restingHeartRate: 60
    )

    private static let fixtures: [NamedFixture] = [
        NamedFixture(name: "1,000 m row, 6:00", evidence: .init(
            activity: .rowing, source: .hevy, activeSeconds: 360, distanceMetres: 1000)),
        NamedFixture(name: "1,000 m row, 5:00 (the 19 September row)", evidence: .init(
            activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: 1000)),
        NamedFixture(name: "1,000 m row, 4:00", evidence: .init(
            activity: .rowing, source: .hevy, activeSeconds: 240, distanceMetres: 1000)),
        NamedFixture(name: "1,000 m row, 3:20", evidence: .init(
            activity: .rowing, source: .hevy, activeSeconds: 200, distanceMetres: 1000)),
        NamedFixture(name: "1,000 m row, 2:30 (beyond the speed cap)", evidence: .init(
            activity: .rowing, source: .hevy, activeSeconds: 150, distanceMetres: 1000)),
        NamedFixture(name: "2,000 m row, 10:00", evidence: .init(
            activity: .rowing, source: .hevy, activeSeconds: 600, distanceMetres: 2000)),
        NamedFixture(name: "5 km run, 30:00", evidence: .init(
            activity: .running, source: .health, activeSeconds: 1800, distanceMetres: 5000)),
        NamedFixture(name: "5 km run, 25:00", evidence: .init(
            activity: .running, source: .health, activeSeconds: 1500, distanceMetres: 5000)),
        NamedFixture(name: "1 km swim, 20:00", evidence: .init(
            activity: .swimming, source: .health, activeSeconds: 1200, distanceMetres: 1000)),
        NamedFixture(name: "1 km swim, 16:40", evidence: .init(
            activity: .swimming, source: .health, activeSeconds: 1000, distanceMetres: 1000)),
        NamedFixture(name: "5 km level walk, 53:34", evidence: .init(
            activity: .walking, source: .health, activeSeconds: 3214, distanceMetres: 5000)),
        NamedFixture(name: "10 km hike, 2:00:00", evidence: .init(
            activity: .hiking, source: .health, activeSeconds: 7200, distanceMetres: 10000)),
        NamedFixture(name: "40 min ride, 150 W", evidence: .init(
            activity: .cycling, source: .health, activeSeconds: 2400, averageWatts: 150)),
        NamedFixture(name: "40 min ride, 225 W", evidence: .init(
            activity: .cycling, source: .health, activeSeconds: 2400, averageWatts: 225)),
        NamedFixture(name: "60 min tennis, Watch-recorded heart rate (synthetic: 150 bpm throughout, max 190, resting 60)", evidence: .init(
            activity: .tennis, source: .health, elapsedSeconds: 3600,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: 150, duration: 3600)],
            heartRateReference: tennisWatchHeartRateReference)),
        NamedFixture(name: "60 min tennis, duration only (elapsed time, no active split)", evidence: .init(
            activity: .tennis, source: .health, elapsedSeconds: 3600)),
        NamedFixture(name: "90 min badminton, elapsed only", evidence: .init(
            activity: .badminton, source: .health, elapsedSeconds: 5400)),
        NamedFixture(name: "4 h golf, elapsed only", evidence: .init(
            activity: .golf, source: .health, elapsedSeconds: 14400)),
        NamedFixture(name: "45 min elliptical, duration only", evidence: .init(
            activity: .elliptical, source: .health, elapsedSeconds: 2700)),
        NamedFixture(name: "30 min HIIT, duration only", evidence: .init(
            activity: .intervals, source: .health, elapsedSeconds: 1800)),
        NamedFixture(name: "45 min yoga", evidence: .init(
            activity: .yoga, source: .health, activeSeconds: 2700)),
        NamedFixture(name: "60 min Pilates", evidence: .init(
            activity: .pilates, source: .health, activeSeconds: 3600)),
        NamedFixture(name: "Unknown activity: \"paddleboarding\"", evidence: .init(
            activity: .unknown("paddleboarding"), source: .health, elapsedSeconds: 1800)),
        NamedFixture(name: "Invalid record (negative distance)", evidence: .init(
            activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: -100))
    ]

    /// The flat rate every activity shared before 22 September 2026, kept
    /// only so the fixtures table can show what each fixture would have
    /// scored under the withdrawn single-rate rule for comparison. It backs
    /// no live constant and `ActivityCandidate.score` never reads it.
    private static let withdrawnSingleRate = 175.0

    /// Re-derives a fixture's base XP under `withdrawnSingleRate` by
    /// replaying the same clamped-factor arithmetic `ActivityCandidateScoring`
    /// uses, since that scorer's performance-path functions are file-private
    /// to their own file and rightly not exposed for a rate nothing scores
    /// with any more. Only called for a fixture that actually scored by
    /// distance or power (the caller checks `result.method` first) — every
    /// other method, including invalid and unsupported records, falls back
    /// to the intensity-weighted figure, because heart-rate fallback,
    /// duration-estimate and flexibility never read either rate, and an
    /// invalid record must never earn a non-zero figure in either column.
    private static func withdrawnBaseXP(_ evidence: ActivityCandidate.Evidence, constants: ActivityCandidate.Constants) -> Double? {
        guard let entry = constants.registry[evidence.activity] else { return nil }
        if let vRef = entry.referenceSpeedMetresPerSecond,
           let distance = evidence.distanceMetres,
           let active = evidence.activeSeconds, active > 0 {
            let factor = min(max(distance / active / vRef, constants.speedFactorFloor), constants.speedFactorCap)
            return withdrawnSingleRate * (distance / vRef / 60) * factor
        }
        if let wRef = entry.referenceWatts,
           let watts = evidence.averageWatts,
           let active = evidence.activeSeconds, active > 0 {
            let factor = min(max(pow(watts / wRef, 1.0 / 3.0), constants.speedFactorFloor), constants.speedFactorCap)
            return withdrawnSingleRate * (active / 60) * factor * factor
        }
        return nil
    }

    private static func renderFixtures() -> String {
        let candidate = ActivityCandidate.Constants.candidate
        var lines = [
            "| Fixture | Method | Base XP (intensity-weighted) | Base XP (withdrawn 175) | Skill allocation |",
            "|---|---|---|---|---|"
        ]
        for fixture in fixtures {
            let result = ActivityCandidate.score(fixture.evidence, constants: candidate)
            let isPerformance = result.method == .performanceDistance || result.method == .performancePower
            let withdrawn = isPerformance ? (withdrawnBaseXP(fixture.evidence, constants: candidate) ?? result.baseXP) : result.baseXP
            lines.append("| \(fixture.name) | \(methodLabel(result.method)) | \(fmt1(result.baseXP)) | \(fmt1(withdrawn)) | \(formatSkillAllocation(result.skillShares)) |")
        }
        lines.append("")
        lines.append("\"Withdrawn\" is what each fixture would have scored under the single flat rate of 175 base XP a reference minute that every activity shared before 22 September 2026 — shown only for comparison, since it backs no live constant. It differs from the intensity-weighted figure only on the performance paths (distance and power), which are the only two paths that ever read a reference-minute rate; heart-rate fallback, duration-estimate and flexibility rows show the same figure in both columns because neither rate applies to them.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Invariants

    private struct InvariantCheck {
        let name: String
        let passed: Bool
    }

    private static func renderInvariants() -> String {
        let candidate = ActivityCandidate.Constants.candidate
        var checks: [InvariantCheck] = []

        do {
            let seconds: [Double] = [360, 300, 240, 200, 150]
            let baseXPs = seconds.map {
                ActivityCandidate.score(
                    .init(activity: .rowing, source: .hevy, activeSeconds: $0, distanceMetres: 1000),
                    constants: candidate
                ).baseXP
            }
            let neverLoses = zip(baseXPs, baseXPs.dropFirst()).allSatisfy { $1 >= $0 - 0.0001 }
            checks.append(InvariantCheck(name: "Faster never loses XP", passed: neverLoses))
        }

        do {
            let single = ActivityCandidate.score(
                .init(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: 1000), constants: candidate)
            let double = ActivityCandidate.score(
                .init(activity: .rowing, source: .hevy, activeSeconds: 600, distanceMetres: 2000), constants: candidate)
            checks.append(InvariantCheck(
                name: "More distance at the same pace earns proportionally more",
                passed: abs(double.baseXP - single.baseXP * 2) < 0.0001
            ))
        }

        do {
            let reference = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
            let noHeartRate = ActivityCandidate.score(
                .init(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: 1000), constants: candidate)
            let highHeartRate = ActivityCandidate.score(
                .init(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: 1000,
                      heartRateSegments: [.init(beatsPerMinute: 180, duration: 300)], heartRateReference: reference),
                constants: candidate)
            let lowHeartRate = ActivityCandidate.score(
                .init(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: 1000,
                      heartRateSegments: [.init(beatsPerMinute: 100, duration: 300)], heartRateReference: reference),
                constants: candidate)
            let allPerformance = [noHeartRate, highHeartRate, lowHeartRate].allSatisfy { $0.method == .performanceDistance }
            let allEqual = abs(noHeartRate.baseXP - highHeartRate.baseXP) < 0.0001
                && abs(noHeartRate.baseXP - lowHeartRate.baseXP) < 0.0001
            checks.append(InvariantCheck(
                name: "Heart rate never changes a performance score",
                passed: allPerformance && allEqual
            ))
        }

        do {
            let hevy = ActivityCandidate.score(
                .init(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: 1000), constants: candidate)
            let health = ActivityCandidate.score(
                .init(activity: .rowing, source: .health, activeSeconds: 300, distanceMetres: 1000), constants: candidate)
            checks.append(InvariantCheck(name: "Hevy and Health evidence score equally", passed: hevy == health))
        }

        do {
            let alone = ActivityCandidate.score(
                .init(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: 1000), constants: candidate)
            let embedded = ActivityCandidate.score(
                .init(activity: .rowing, source: .hevy, activeSeconds: 300, elapsedSeconds: 5400, distanceMetres: 1000),
                constants: candidate)
            checks.append(InvariantCheck(
                name: "An embedded row scores from its own active time, not the enclosing session",
                passed: alone.baseXP == embedded.baseXP && alone.method == embedded.method
            ))
        }

        do {
            let invalidCases: [ActivityCandidate.Evidence] = [
                .init(activity: .rowing, source: .hevy, activeSeconds: 300, distanceMetres: -100),
                .init(activity: .rowing, source: .hevy, activeSeconds: .nan, distanceMetres: 1000),
                .init(activity: .rowing, source: .hevy, activeSeconds: 0, distanceMetres: 1000),
                .init(activity: .rowing, source: .hevy, distanceMetres: 1000),
                .init(activity: .rowing, source: .hevy, activeSeconds: 400, elapsedSeconds: 300, distanceMetres: 1000)
            ]
            let allInvalid = invalidCases.allSatisfy {
                let result = ActivityCandidate.score($0, constants: candidate)
                return result.method == .invalid && result.baseXP == 0 && result.skillShares.isEmpty
            }
            checks.append(InvariantCheck(name: "Invalid records never score", passed: allInvalid))
        }

        do {
            let tennis = ActivityCandidate.score(
                .init(activity: .tennis, source: .health, elapsedSeconds: 3600), constants: candidate)
            let elliptical = ActivityCandidate.score(
                .init(activity: .elliptical, source: .health, elapsedSeconds: 45 * 60), constants: candidate)
            let none = ActivityCandidate.score(
                .init(activity: .tennis, source: .health), constants: candidate)
            let explicitPolicy = tennis.method == .durationEstimate
                && elliptical.method == .durationEstimate
                && none.method == .insufficientEvidence
            checks.append(InvariantCheck(
                name: "Duration-only evidence follows an explicit, never-silent policy",
                passed: explicitPolicy
            ))
        }

        do {
            let walkReferenceSpeed = 5.6 * 1000 / 3600
            let shortWalk = ActivityCandidate.score(
                .init(activity: .walking, source: .health, activeSeconds: 60, distanceMetres: walkReferenceSpeed * 60),
                constants: candidate)
            let hikeReferenceSpeed = 5.0 * 1000 / 3600
            let shortHike = ActivityCandidate.score(
                .init(activity: .hiking, source: .health, activeSeconds: 60, distanceMetres: hikeReferenceSpeed * 60),
                constants: candidate)
            let alwaysEndurance = shortWalk.skillShares[.endurance] != nil && shortWalk.skillShares[.conditioning] == nil
                && shortHike.skillShares[.endurance] != nil && shortHike.skillShares[.conditioning] == nil
            checks.append(InvariantCheck(
                name: "Walks and hikes always credit Endurance, whatever their length",
                passed: alwaysEndurance
            ))
        }

        do {
            let referenceSpeed = 500.0 / 150.0
            let atBoundary = ActivityCandidate.score(
                .init(activity: .rowing, source: .hevy, activeSeconds: 600, distanceMetres: referenceSpeed * 600),
                constants: candidate)
            let overBoundary = ActivityCandidate.score(
                .init(activity: .rowing, source: .hevy, activeSeconds: 601, distanceMetres: referenceSpeed * 601),
                constants: candidate)
            let atBoundaryConditions = atBoundary.skillShares[.conditioning] != nil && atBoundary.skillShares[.endurance] == nil
            let overBoundaryConditions = overBoundary.skillShares[.endurance] != nil && overBoundary.skillShares[.conditioning] == nil
            checks.append(InvariantCheck(
                name: "The Conditioning/Endurance split falls exactly at the ten-minute boundary",
                passed: atBoundaryConditions && overBoundaryConditions
            ))
        }

        var lines = ["| Invariant | Result |", "|---|---|"]
        for check in checks {
            lines.append("| \(check.name) | \(check.passed ? "PASS" : "FAIL") |")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Parity with lifting

    private static func renderParity() throws -> String {
        let candidate = ActivityCandidate.Constants.candidate
        let workingSet = try ActivityCandidate.Constants.workingSetBaseXP()

        var lines = [
            "Decision 39's working set (\(fmt1(workingSet)) base XP: five reps at 85 per cent of a 100 kg bench by an 80 kg lifter, one normal working set, scored under the real `LiftingXP` formula) against ten minutes at each activity's own reference pace:",
            "",
            "| Activity | Reference-minute rate | 10 reference minutes base XP | Ratio to one working set |",
            "|---|---|---|---|"
        ]
        for reference in pricedReferences {
            let rate = rate(for: reference, constants: candidate)
            let tenMinutes = rate * 10
            lines.append("| \(reference.label) | \(fmt1(rate)) | \(fmt1(tenMinutes)) | \(fmt1(tenMinutes / workingSet)) |")
        }
        lines.append("")
        lines.append("Earned XP (`P` applied) at specific levels, for rowing and running — decision 39's own two skills:")
        lines.append("")
        lines.append("| Level | Working-set earned XP | Rowing 10 reference minutes earned XP | Rowing ratio | Running 10 reference minutes earned XP | Running ratio |")
        lines.append("|---|---|---|---|---|---|")
        let rowingRate = candidate.registry[.rowing]!.referenceMinuteXP(constants: candidate) ?? 0
        let runningRate = candidate.registry[.running]!.referenceMinuteXP(constants: candidate) ?? 0
        for level in [1, 20, 50, 80] {
            let p = ScoringVersion.v5.levelMultiplier(forLevel: level)
            let workingSetEarned = workingSet * p
            let rowingEarned = rowingRate * 10 * p
            let runningEarned = runningRate * 10 * p
            lines.append("| \(level) | \(fmt1(workingSetEarned)) | \(fmt1(rowingEarned)) | \(fmt1(rowingEarned / workingSetEarned)) | \(fmt1(runningEarned)) | \(fmt1(runningEarned / workingSetEarned)) |")
        }
        lines.append("")
        lines.append("The ratio is constant across levels because the working set and the ten reference minutes are compared at equal levels, so both sides take the same level multiplier `P` and it cancels out of the ratio.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Weekly progression

    private struct WeeklySchedule {
        let name: String
        let sessions: [ActivityCandidate.Evidence]
    }

    private static let milestoneLevels = [20, 50, 80, 99]
    private static let horizonWeeks = 520 // 10 years at 52 weeks/year.

    private static let weeklySchedules: [WeeklySchedule] = [
        WeeklySchedule(
            name: "S1 \"Rower\" — three 2,000 m rows at 8:00 a week",
            sessions: Array(repeating: ActivityCandidate.Evidence(
                activity: .rowing, source: .hevy, activeSeconds: 480, distanceMetres: 2000
            ), count: 3)
        ),
        WeeklySchedule(
            name: "S2 \"Runner\" — three 5 km runs at 30:00 a week",
            sessions: Array(repeating: ActivityCandidate.Evidence(
                activity: .running, source: .health, activeSeconds: 1800, distanceMetres: 5000
            ), count: 3)
        ),
        WeeklySchedule(
            name: "S3 \"Mixed\" — two 5 km runs at 32:30, one 60-minute duration-only tennis, one 45-minute yoga a week",
            sessions: [
                ActivityCandidate.Evidence(activity: .running, source: .health, activeSeconds: 1950, distanceMetres: 5000),
                ActivityCandidate.Evidence(activity: .running, source: .health, activeSeconds: 1950, distanceMetres: 5000),
                ActivityCandidate.Evidence(activity: .tennis, source: .health, elapsedSeconds: 3600),
                ActivityCandidate.Evidence(activity: .yoga, source: .health, activeSeconds: 2700)
            ]
        )
    ]

    /// Simulates a schedule week by week from level 1 (0 XP) in every skill
    /// it feeds, applying the level multiplier `P` at each skill's own
    /// current level immediately before each session that credits it — no
    /// decay, Energy, muscle memory or equipment, as the plan requires.
    /// Sessions within a week run in the schedule's declared order so a
    /// level crossed mid-week is reflected in `P` for the session after it.
    private static func simulateWeeks(
        schedule: WeeklySchedule, constants: ActivityCandidate.Constants
    ) -> [Skill: [Int: Int?]] {
        let sessionShares = schedule.sessions.map { ActivityCandidate.score($0, constants: constants).skillShares }
        let receivingSkills = Set(sessionShares.flatMap(\.keys))
        var totalXP: [Skill: Double] = [:]
        var reachedWeek: [Skill: [Int: Int]] = [:]
        let maxMilestone = milestoneLevels.max()!

        weekLoop: for week in 1...horizonWeeks {
            for shares in sessionShares {
                for skill in shares.keys.sorted(by: { skillOrder[$0]! < skillOrder[$1]! }) {
                    let baseShare = shares[skill]!
                    let currentLevel = LevelCurve.level(forXP: Int(totalXP[skill, default: 0]))
                    let p = ScoringVersion.v5.levelMultiplier(forLevel: currentLevel)
                    totalXP[skill, default: 0] += baseShare * p
                }
            }
            for skill in receivingSkills {
                let level = LevelCurve.level(forXP: Int(totalXP[skill, default: 0]))
                for milestone in milestoneLevels where level >= milestone && reachedWeek[skill]?[milestone] == nil {
                    reachedWeek[skill, default: [:]][milestone] = week
                }
            }
            if receivingSkills.allSatisfy({ reachedWeek[$0]?[maxMilestone] != nil }) {
                break weekLoop
            }
        }

        var result: [Skill: [Int: Int?]] = [:]
        for skill in receivingSkills {
            var levels: [Int: Int?] = [:]
            for milestone in milestoneLevels {
                levels[milestone] = reachedWeek[skill]?[milestone]
            }
            result[skill] = levels
        }
        return result
    }

    private static func renderWeeklyProgression() -> String {
        let candidate = ActivityCandidate.Constants.candidate
        var lines: [String] = []
        for schedule in weeklySchedules {
            lines.append("**\(schedule.name)**")
            lines.append("")
            lines.append("| Skill | Weeks to 20 | Weeks to 50 | Weeks to 80 | Weeks to 99 |")
            lines.append("|---|---|---|---|---|")
            let progress = simulateWeeks(schedule: schedule, constants: candidate)
            for skill in progress.keys.sorted(by: { skillOrder[$0]! < skillOrder[$1]! }) {
                let milestones = progress[skill]!
                let cells = milestoneLevels.map { milestone -> String in
                    if let inner = milestones[milestone], let week = inner { return String(week) }
                    return "> \(horizonWeeks)"
                }
                lines.append("| \(skill.displayName) | \(cells[0]) | \(cells[1]) | \(cells[2]) | \(cells[3]) |")
            }
            lines.append("")
        }
        lines.append("Decay, Energy, muscle memory and equipment are excluded from this simulation, as the plan requires: every week runs exactly the schedule's declared sessions, with no rest days, illness or missed weeks.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Proposed constants

    private static let registryOrder: [ActivityCandidate.ActivityType] = [
        .rowing, .running, .walking, .hiking, .swimming, .cycling,
        .elliptical, .stairClimbing, .intervals, .crossTraining, .mixedCardio, .jumpRope,
        .tennis, .badminton, .golf
    ]

    private static let paceSourceLabels: [ActivityCandidate.ActivityType: String] = [
        .rowing: "sources.md §1, plan D1 (already agreed)",
        .running: "sources.md §1, plan D1 (already agreed)",
        .walking: "sources.md §1 (Compendium's \"brisk\" band, above Bohannon & Andrews' comfortable pace)",
        .hiking: "sources.md §1 (Naismith's Rule, flat-equivalent)",
        .swimming: "sources.md §1 (USMS pace chart, fast edge of \"solid recreational\")",
        .cycling: "sources.md §1 (Strava aggregate rider telemetry)"
    ]

    private static let wattsSourceLabels: [ActivityCandidate.ActivityType: String] = [
        .rowing: "sources.md §3 (Concept2's published watts formula at the reference pace)",
        .cycling: "sources.md §3 (≈2.1 W/kg for a 70 kg rider, lower-middle of the \"beginner\" power-to-weight band)"
    ]

    private static let metSourceLabels: [ActivityCandidate.ActivityType: String] = [
        .rowing: "sources.md §7 (Compendium code 02072, \"Rowing, stationary, 100 to 149 watts, vigorous effort\", verified against the primary PDF)",
        .running: "sources.md §7 (Compendium code 12050, \"Running, 6–6.3 mph (10 min/mile)\", verified against the primary PDF)",
        .walking: "sources.md §7 (Compendium code 17200, \"Walking, 3.5 to 3.9 mph, level, brisk\", verified against the primary PDF)",
        .hiking: "sources.md §7 (Compendium code 17080, \"Hiking, cross country\", verified against the primary PDF)",
        .swimming: "sources.md §7 (Compendium code 18290, \"Swimming, crawl, medium speed\", verified against the primary PDF)",
        .cycling: "sources.md §7 (Compendium code 01040, \"Bicycling, 14–15.9 mph, racing or leisure, fast\", verified against the primary PDF)",
        .elliptical: "sources.md §4 (Compendium moderate band; vigorous unused, conservative default)",
        .stairClimbing: "sources.md §4 (Compendium stair treadmill ergometer)",
        .intervals: "sources.md §4 (Compendium HIIT moderate band; vigorous unused, conservative default)",
        .crossTraining: "sources.md §4 — Assumption (2024 edition unconfirmed; 2011 figure not carried forward)",
        .mixedCardio: "sources.md §4 — Assumption (2024 edition unconfirmed; 2011 figure not carried forward)",
        .jumpRope: "sources.md §4 (Compendium rope skipping, general)",
        .tennis: "sources.md §4 (Compendium Taylor 420 singles code)",
        .badminton: "sources.md §4 (Compendium social singles/doubles code)",
        .golf: "sources.md §4 (Compendium walking, carrying clubs code)"
    ]

    private static let powerMetSourceLabels: [ActivityCandidate.ActivityType: String] = [
        .cycling: "sources.md §7 (Compendium code 01228, \"Bicycling, stationary, 126–150 watts\", verified against the primary PDF)"
    ]

    private static let activeShareSourceLabels: [ActivityCandidate.ActivityType: String] = [
        .tennis: "sources.md §5 (Reilly & Palmer, club-standard measured effective playing time, 27.9%)",
        .badminton: "sources.md §5 (measured match-play figures, ~31%/32.3%)",
        .golf: "sources.md §5 (measured walking-alone share of an 18-hole round, ≈42%; the swing/wait split was not recoverable)"
    ]

    private static func renderProposedConstants() -> String {
        let candidate = ActivityCandidate.Constants.candidate

        var lines = ["| Constant | Value | Source |", "|---|---|---|"]
        lines.append("| Speed factor cap | \(fmt1(candidate.speedFactorCap))× | Decision D1 |")
        lines.append("| Speed factor floor | \(fmt1(candidate.speedFactorFloor)) | sources.md §2 — Assumption (no per-activity physiological evidence found; proposed uniformly) |")
        lines.append("| Duration-estimate discount | \(fmt1(candidate.durationEstimateDiscount)) | Rule D2 |")
        lines.append("| Assumed maximal MET | \(fmt1(candidate.assumedMaximalMET)) | sources.md §6 — Assumption (Kaminsky et al. 2015 FRIEND registry brackets 8–14 across ages and sexes); also the divisor for every reference-minute rate below |")
        lines.append("| Conditioning/Endurance boundary | 10:00 (600 s) | Decision D3 (22 September 2026) |")
        lines.append("| Flexibility XP per minute | \(fmt1(candidate.flexibilityXPPerMinute)) | Decision D3 — half of Prayer's 136 a minute |")
        lines.append("| Flexibility full-rate minutes | \(Int(candidate.flexibilityFullMinutes)) | Decision 8 |")
        lines.append("| Flexibility half-rate minutes | \(Int(candidate.flexibilityHalfMinutes)) | Decision 8 |")
        lines.append("| Muscle-group / opposite-cardio share | 0.33 | Decision 17 |")

        for type in registryOrder {
            guard let entry = candidate.registry[type] else { continue }
            let label = activityDisplayName(type)
            if let referenceSpeed = entry.referenceSpeedMetresPerSecond {
                if type == .cycling {
                    lines.append("| \(label) reference speed | \(fmt1(referenceSpeed * 3.6)) km/h | \(paceSourceLabels[type] ?? "") |")
                } else {
                    let perMetres: Double = type == .rowing ? 500 : (type == .swimming ? 100 : 1000)
                    lines.append("| \(label) reference pace | \(paceString(speedMetresPerSecond: referenceSpeed, perMetres: perMetres)) per \(Int(perMetres)) m | \(paceSourceLabels[type] ?? "") |")
                }
            }
            if let referenceWatts = entry.referenceWatts {
                lines.append("| \(label) reference power | \(fmt1(referenceWatts)) W | \(wattsSourceLabels[type] ?? "") |")
            }
            if let paceMET = entry.metAtReferencePace {
                let suffix = entry.metAtReferencePower != nil ? " (outdoor speed)" : ""
                lines.append("| \(label) MET\(suffix) | \(fmt1(paceMET)) | \(metSourceLabels[type] ?? "") |")
            } else {
                lines.append("| \(label) MET | \(fmt1(entry.met)) | \(metSourceLabels[type] ?? "") |")
            }
            if let powerMET = entry.metAtReferencePower {
                lines.append("| \(label) MET (stationary power) | \(fmt1(powerMET)) | \(powerMetSourceLabels[type] ?? "") |")
            }
            if let activeShare = entry.activeShare {
                lines.append("| \(label) active-time share | \(fmt2(activeShare)) | \(activeShareSourceLabels[type] ?? "") |")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Questions for sign-off

    private static func renderQuestions() -> String {
        let candidate = ActivityCandidate.Constants.candidate
        let golfResult = ActivityCandidate.score(
            .init(activity: .golf, source: .health, elapsedSeconds: 14400), constants: candidate
        )
        let lines = [
            "1. Are the reference paces proposed per activity — rowing 2:30/500 m, running 6:00/km, walking 10:43/km, hiking 12:00/km, swimming 2:00/100 m, cycling 25 km/h outdoor / 150 W stationary — acceptable as the \"moderately hard\" reference, or should any be revised?",
            "2. Is a uniform speed-factor floor of \(fmt1(candidate.speedFactorFloor)) acceptable across every distance activity, or should floors be set per activity once more evidence is found?",
            "3. Are tennis, badminton and golf's measured active-time shares (0.28, 0.31, 0.42) acceptable in preference to sources.md's separately-labelled gameplay proposals (0.20, 0.30, 0.45), and — separately — could the Compendium's MET figures for these sports already average the pauses into their intensity, which would make applying any active-time share on top of them double-count the rest periods?",
            "4. The 4-hour golf fixture (elapsed only) scores \(fmt1(golfResult.baseXP)) base XP entirely from its duration — does that result look right at the scale it lands at against the other fixtures in this report?",
            "5. Is the assumed maximal MET of \(fmt1(candidate.assumedMaximalMET)) acceptable as a working figure for the duration-estimate path and for every reference-minute rate, given it saturates the top heart-rate-reserve band for every Compendium activity at or above 10 MET?",
            "6. Are the assumption-marked constants in the proposed-constants table above — the cross-training and mixed-cardio MET figures, and the maximal-MET assumption — acceptable to build Phase 1 on, or does any of them need a primary source found first?",
            "7. Are the verified reference-pace METs listed in \"How a reference minute is priced\" acceptable, given that bands make the rate step rather than slide — a rower half a MET point from a band edge earns the same as one at its centre, and cycling's two reference METs (8.0 stationary, band 3; 10.0 outdoor, band 5) land two bands apart despite both describing a \"moderately hard\" recreational effort?"
        ]
        return lines.joined(separator: "\n")
    }
}
