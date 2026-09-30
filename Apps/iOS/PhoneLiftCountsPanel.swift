import IronroadCore
import Foundation
import SwiftUI

/// The OSRS-style count lines and milestone banner after a workout
/// (`design/concepts/records/2026-09-22-3-workout-counts.png`). Hidden
/// entirely while loading, on error, on a 404 (nothing trained maps to a
/// lift) and when there are no lines, so an old workout or a Health award
/// shows nothing new (plan 2026-09-27, Task 14).
struct PhoneLiftCountsPanel: View {
    let workoutID: String
    @ObservedObject var settings: ConnectionSettings
    @StateObject private var model: PhoneLiftCountsViewModel

    init(workoutID: String, settings: ConnectionSettings) {
        self.workoutID = workoutID
        self.settings = settings
        _model = StateObject(wrappedValue: PhoneLiftCountsViewModel(workoutID: workoutID, settings: settings))
    }

    var body: some View {
        Group {
            if let payload = model.payload, !payload.lines.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    if let banner = Self.bannerCandidate(payload) {
                        milestoneBanner(banner.milestone, name: banner.name)
                    }

                    Text(LiftRecordCopy.countsHeading)
                        .font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(IronroadStyle.figure)

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(payload.lines) { line in
                            styledCountLine(name: line.name, count: line.sessions)
                                .font(.system(size: 12, weight: .semibold))
                            ForEach(Array(line.milestones.enumerated()), id: \.offset) { _, milestone in
                                Text(LiftRecordCopy.milestoneLine(name: line.name, milestone))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(IronroadStyle.levelUp)
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .stoneSurface(IronroadStyle.inset, border: IronroadStyle.phoneBevelDark, cornerRadius: 4, seed: 3_500)
                }
                .accessibilityIdentifier("phone.workout.counts")
            }
        }
        .task(id: settings.configurationVersion) {
            await model.refresh()
        }
    }

    private func milestoneBanner(_ milestone: LiftMilestonePayload, name: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "medal.fill")
                .font(.system(size: 28))
                .foregroundStyle(IronroadStyle.levelUp)
                .frame(width: 48, height: 48)
                .skillTileSurface(colour: IronroadStyle.skillStone, seed: 3_501, cornerCut: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(LiftRecordCopy.milestoneBannerTitle())
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.levelUp)
                Text(LiftRecordCopy.milestoneBannerBody(name: name, milestone))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(IronroadStyle.cream)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(IronroadStyle.phoneSelectedTile, border: IronroadStyle.levelUp.opacity(0.8), cornerRadius: 4, seed: 3_502)
        .accessibilityIdentifier("phone.workout.counts.banner")
    }

    /// Renders `LiftRecordCopy.countLine` unchanged, colouring only the
    /// number the concept marks red; the registered string itself is not
    /// altered, only its presentation.
    private func styledCountLine(name: String, count: Int) -> Text {
        let full = LiftRecordCopy.countLine(name: name, count: count)
        guard let colonRange = full.range(of: ": ") else {
            return Text(full).foregroundColor(IronroadStyle.cream)
        }
        let prefix = String(full[..<colonRange.upperBound])
        let suffix = String(full[colonRange.upperBound...])
        return Text(prefix).foregroundColor(IronroadStyle.cream)
            + Text(suffix).foregroundColor(IronroadStyle.decayText)
    }

    /// The largest milestone crossed this workout, across every line:
    /// ranked by how many thresholds of its unit it takes to reach it (so a
    /// rarer milestone always outranks a common one), repetitions before
    /// sessions at equal rank.
    private static func bannerCandidate(
        _ payload: WorkoutLiftCountsPayload
    ) -> (milestone: LiftMilestonePayload, name: String)? {
        let candidates = payload.lines.flatMap { line in
            line.milestones.map { (milestone: $0, name: line.name) }
        }
        return candidates.max { lhs, rhs in
            let lhsRank = rank(lhs.milestone)
            let rhsRank = rank(rhs.milestone)
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            return lhs.milestone.unit == .sessions && rhs.milestone.unit == .repetitions
        }
    }

    private static func rank(_ milestone: LiftMilestonePayload) -> Int {
        LiftMilestones.crossed(milestone.unit, from: 0, to: milestone.threshold).count
    }
}

@MainActor
final class PhoneLiftCountsViewModel: ObservableObject {
    @Published private(set) var payload: WorkoutLiftCountsPayload?

    private let workoutID: String
    private let settings: ConnectionSettings
    private var refreshGeneration = 0

    init(workoutID: String, settings: ConnectionSettings) {
        self.workoutID = workoutID
        self.settings = settings
    }

    func refresh() async {
        refreshGeneration &+= 1
        let generation = refreshGeneration
        let configurationVersion = settings.configurationVersion

        guard let configuration = settings.configuration else {
            payload = nil
            return
        }

        do {
            let response = try await SkillsAPIClient(
                baseURL: configuration.url,
                readKey: configuration.key
            ).workoutCounts(id: workoutID)
            guard generation == refreshGeneration,
                  configurationVersion == settings.configurationVersion
            else { return }
            payload = response
        } catch {
            guard generation == refreshGeneration else { return }
            // Loading, 404, and every transport failure look the same here:
            // no new lines, so the panel stays hidden rather than showing an
            // error over what might simply be a Health award or old workout.
            payload = nil
        }
    }
}
