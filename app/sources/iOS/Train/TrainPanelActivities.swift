import ActivityKit
import Foundation
import IronroadCore

/// The panel by the system's Live Activities. It uses no push: only the app
/// itself ever changes it.
@MainActor
final class TrainPanelActivities: TrainPanelPresenting {
    private typealias Panel = Activity<TrainActivityAttributes>

    var isAllowed: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func shown() -> [(id: String, workoutID: UUID)] {
        Panel.activities.filter { $0.activityState == .active || $0.activityState == .stale }.map { ($0.id, $0.attributes.workoutID) }
    }

    func start(_ attributes: TrainActivityAttributes, _ state: TrainPanelState) throws -> String {
        try Panel.request(attributes: attributes, content: .init(state: state, staleDate: state.staleAt), pushType: nil).id
    }

    func update(_ id: String, _ state: TrainPanelState, alert: TrainPanelAlert?) async {
        let shown = alert.map { AlertConfiguration(title: "\($0.title)", body: "\($0.body)", sound: Self.sound($0)) }
        await Self.update(id, .init(state: state, staleDate: state.staleAt), shown)
    }

    func endAll(except id: String?) async { await Self.end(except: id) }

    /// An alert has no form without a sound, so a silent one is a file with nothing in it. It is still felt.
    private static func sound(_ alert: TrainPanelAlert) -> AlertConfiguration.AlertSound {
        let isQuiet = alert.obeysSoundSwitch && !UserDefaults.standard.bool(forKey: AppSoundPreferenceStore.enabledKey)
        return isQuiet ? .named("TrainPanelSilent.caf") : .default
    }

    // An `Activity` may not be handed from one actor to another, so each is
    // found and used in one place.

    private nonisolated static func update(_ id: String, _ content: ActivityContent<TrainPanelState>, _ alert: AlertConfiguration?) async {
        await Panel.activities.first { $0.id == id }?.update(content, alertConfiguration: alert)
    }

    private nonisolated static func end(except id: String?) async {
        for panel in Panel.activities where panel.id != id { await panel.end(nil, dismissalPolicy: .immediate) }
    }
}
