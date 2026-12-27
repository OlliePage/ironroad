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
        case .sets(let skill, let entry, _), .workout(let skill, let entry): "phone.skill.\(skill.rawValue).entry.\(entry.id)"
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

    var body: some View {
        switch route {
        case .sets(let skill, let entry, let version):
            PhoneSkillSetLedgerScreen(entry: entry, skill: skill, settings: settings, sourceConfigurationVersion: version,
                viewModel: place?.setLedger(entry, skill: skill, version: version, settings: settings))
                .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
        case .workout(_, let entry):
            if let destination = SkillLedgerWorkoutDestination(entry: entry) { workout(destination, entry) }
        case .mindful(_, let entry, let version):
            PhoneMindfulAwardDetailScreen(entry: entry, settings: settings, sourceConfigurationVersion: version,
                                          healthPreferences: healthPreferences)
                .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
        case .skill, .xpHistory, .lift:
            EmptyView()
        }
    }

    private func workout(_ destination: SkillLedgerWorkoutDestination, _ entry: SkillLedgerEntryPayload) -> some View {
        #if DEBUG
        let sample = place?.samples?.workout(around: entry)
        #else
        let sample: WorkoutDetailPayload? = nil
        #endif
        return PhoneWorkoutDetailScreen(
            summary: WorkoutSummaryPayload(id: destination.workoutID, title: destination.title, startedAt: nil,
                endedAt: entry.occurredAt, exerciseCount: 0, attributions: [], detailsAvailable: true),
            settings: settings, xpFinalizationRevision: 0,
            detailRequest: { url, key, _ in
                if let sample { return sample }
                let client = SkillsAPIClient(baseURL: url, readKey: key)
                let detail = try await destination.load { id, original in
                    do { return try await client.workout(id: id, frozenOriginal: original) }
                    catch SkillsAPIError.server(status: 404) { return nil }
                }
                guard let detail else { throw SkillsAPIError.server(status: 404) }
                return detail
            }, depth: PhoneShellNavigationDepth.secondPush)
            .phoneShellNavigationDepth(PhoneShellNavigationDepth.secondPush)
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
            case .sets, .workout, .mindful:
                SkillsDestination(route: route, place: place, settings: settings)
            }
        }
    }
}
