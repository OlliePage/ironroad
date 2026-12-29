import IronroadCore
import SwiftUI

private struct SkillsKeepsPlaceKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True inside the Skills tab, whose stack keeps a list of what is open.
    /// A skill's page shown anywhere else opens its rows for itself.
    var skillsKeepsPlace: Bool {
        get { self[SkillsKeepsPlaceKey.self] }
        set { self[SkillsKeepsPlaceKey.self] = newValue }
    }
}

/// A link to one page of the Skills tab.
struct SkillsLink<Destination: View, Label: View>: View {
    let route: SkillsRoute
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label
    @Environment(\.skillsKeepsPlace) private var keepsPlace

    var body: some View {
        if keepsPlace {
            NavigationLink(value: route, label: label).phoneLinkIndicatorHidden()
        } else {
            NavigationLink(destination: destination, label: label).phoneLinkIndicatorHidden()
        }
    }
}

extension SkillsRoute {
    /// The identifier of the row that opens it.
    var linkIdentifier: String {
        switch self {
        case .mindful: "phone.mindful.award.open"
        case .sets(let skill, let entry, _), .workout(let skill, let entry), .inWorkout(let skill, let entry, _):
            "phone.skill.\(skill.rawValue).entry.\(entry.id)"
        case .skill, .xpHistory, .lift: "phone.skill.\(skill.rawValue)"
        }
    }
}

/// What a history row opens, the same page over an iPhone's list and inside an
/// iPad's column.
struct SkillsDestination: View {
    let route: SkillsRoute
    let place: SkillsPlace?
    @ObservedObject var settings: ConnectionSettings
    var healthPreferences: UserDefaults = .standard
    @Environment(\.shellLayout) private var shell

    var body: some View {
        switch route {
        case .sets(let skill, let entry, let version):
            PhoneSkillSetLedgerScreen(entry: entry, skill: skill, settings: settings, sourceConfigurationVersion: version,
                viewModel: place?.setLedger(entry, skill: skill, version: version, settings: settings))
                .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
        case .workout(let skill, let entry):
            if let destination = SkillLedgerWorkoutDestination(entry: entry) {
                let depth = PhoneShellNavigationDepth.secondPush
                PhoneWorkoutDetailScreen(
                    summary: WorkoutSummaryPayload(id: destination.workoutID, title: destination.title, startedAt: nil,
                        endedAt: entry.occurredAt, exerciseCount: 0, attributions: [], detailsAvailable: true),
                    settings: settings, xpFinalizationRevision: 0,
                    viewModel: place?.workout(destination, entry, skill: skill, settings: settings),
                    detailRequest: destination.detail, depth: depth)
                    .modifier(look(skill, entry))
                    .phoneShellNavigationDepth(depth)
            }
        case .inWorkout(let skill, let entry, let page):
            if let place, let destination = SkillLedgerWorkoutDestination(entry: entry) {
                LogInnerPage(route: page, model: place.workout(destination, entry, skill: skill, settings: settings),
                             workoutDepth: PhoneShellNavigationDepth.secondPush)
                    .modifier(look(skill, entry))
            }
        case .mindful(_, let entry, let version):
            PhoneMindfulAwardDetailScreen(entry: entry, settings: settings, sourceConfigurationVersion: version,
                                          healthPreferences: healthPreferences)
                .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
        case .skill, .xpHistory, .lift:
            EmptyView()
        }
    }

    private func look(_ skill: Skill, _ entry: SkillLedgerEntryPayload) -> LogLookOutsideLog {
        LogLookOutsideLog(isPad: shell.style == .pad, opening: place == nil ? .byItself : .inSkills(skill, entry))
    }
}

extension SkillLedgerWorkoutDestination {
    /// The workout this row came from, or the one that took its place in Hevy.
    var detail: @Sendable (URL, String, String) async throws -> WorkoutDetailPayload {
        { url, key, _ in
            let client = SkillsAPIClient(baseURL: url, readKey: key)
            let detail = try await load { id, original in
                do { return try await client.workout(id: id, frozenOriginal: original) }
                catch SkillsAPIError.server(status: 404) { return nil }
            }
            guard let detail else { throw SkillsAPIError.server(status: 404) }
            return detail
        }
    }
}

/// The page a place in the iPhone's stack stands for.
struct PhoneSkillsDestination: View {
    let route: SkillsRoute
    let place: SkillsPlace
    @ObservedObject var grid: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    let xpFinalizationRevision: Int
    let refreshSkills: @MainActor () async -> Void

    var body: some View {
        if let snapshot = grid.snapshots.first(where: { $0.skill == route.skill }) {
            switch route {
            case .skill:
                PhoneSkillDetailScreen(snapshot: snapshot, skillGridViewModel: grid, settings: settings,
                    xpFinalizationRevision: xpFinalizationRevision, refreshSkills: refreshSkills, place: place)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
            case .xpHistory(let skill):
                PhoneSkillXPLedgerScreen(snapshot: snapshot, settings: settings,
                    viewModel: place.ledger(for: skill, settings: settings), place: place)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
            case .lift(let skill, let lift):
                PhoneLiftRecordScreen(record: place.latest(lift, of: skill, settings: settings), skill: skill)
                    .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
            case .sets, .workout, .inWorkout, .mindful:
                SkillsDestination(route: route, place: place, settings: settings)
            }
        }
    }
}
