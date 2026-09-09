import IronroadCore
import SwiftUI

enum PhoneWorkoutDestination: String, CaseIterable, Identifiable {
    case stats, workouts, settings
    var id: String { rawValue }
    var title: String {
        switch self { case .stats: "Stats"; case .workouts: "Workouts"; case .settings: "Settings" }
    }
    var icon: String {
        switch self { case .stats: "NavSkills"; case .workouts: "NavLog"; case .settings: "NavSettings" }
    }
    var accessibilityID: String {
        switch self {
        case .stats: "phone.navigation.skills"
        case .workouts: "phone.navigation.adventure-log"
        case .settings: "phone.navigation.settings"
        }
    }
}

/// The workout experience owns read models and presentation only. No game or
/// Energy service is needed to construct this view or any of its destinations.
struct PhoneWorkoutRootScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var notifications: PhoneNotificationCoordinator
    @ObservedObject var experience: PhoneExperiencePreference
    @ObservedObject private var inbox: PhoneOutcomeInbox
    @StateObject private var coordinator: PhoneWorkoutRefreshCoordinator
    @State private var destination: PhoneWorkoutDestination = .stats
    @Environment(\.scenePhase) private var scenePhase
    private let runsLiveRefreshes: Bool

    init(settings: ConnectionSettings, notifications: PhoneNotificationCoordinator,
         experience: PhoneExperiencePreference, runsLiveRefreshes: Bool = true,
         coordinator: PhoneWorkoutRefreshCoordinator? = nil) {
        self.settings = settings
        self.notifications = notifications
        self.experience = experience
        self.runsLiveRefreshes = runsLiveRefreshes
        _inbox = ObservedObject(wrappedValue: notifications.inbox)
        _coordinator = StateObject(wrappedValue: coordinator ?? PhoneWorkoutRefreshCoordinator(
            settings: settings, inbox: notifications.inbox
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            if let message = inbox.receiptSyncMessage ?? inbox.errorMessage {
                Button { inbox.openInbox() } label: {
                    HStack(spacing: 8) {
                        Text(message).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.cream)
                    .padding(10)
                }
                .accessibilityIdentifier("phone.workout.outcome-sync-status")
            }

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            navigationBar
        }
        .background { PhoneDestinationBackground() }
        .overlay(alignment: .top) {
            if let banner = inbox.banner {
                PhoneOutcomeBanner(content: banner, renderIdentity: inbox.presentationIdentity,
                    open: { inbox.selectBanner() }, dismiss: { inbox.dismissBanner(eventID: banner.id) },
                    didRenderCanonical: { await inbox.didRenderCanonical($0) })
                    .padding(.horizontal, 12)
                    .padding(.top, 54)
            } else if case .waiting(let count) = inbox.launchRule {
                PhoneOutcomeWaitingBanner(count: count, openOldest: { inbox.openOldest() },
                                          openInbox: { inbox.openInbox() })
                    .padding(.horizontal, 12)
                    .padding(.top, 54)
            }
        }
        .sheet(isPresented: $inbox.isShowingInbox) {
            PhoneOutcomeInboxScreen(inbox: inbox, openAdventureLog: { destination = .workouts }, historyActionLabel: "Workouts")
        }
        .fullScreenCover(item: $inbox.presentedDetail) { detail in
            PhoneWorkoutOutcomeScreen(detail: detail, inbox: inbox,
                performStoredAction: routeStoredAction,
                openAdventureLog: { destination = .workouts }, historyActionLabel: "Workouts")
        }
        .onAppear { coordinator.setActive(runsLiveRefreshes && scenePhase == .active) }
        .onChange(of: scenePhase) { _, phase in
            coordinator.setActive(runsLiveRefreshes && phase == .active)
        }
        .onDisappear {
            // A full-screen outcome is still the active workout experience.
            // Keep its post-arrival reads alive while the celebration is open.
            if inbox.presentedDetail == nil || experience.selection != .workouts {
                coordinator.setActive(false)
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.workout.root")
    }

    private var header: some View {
            HStack {
                Text("IRONROAD")
                    .font(IronroadStyle.gameFont(size: 25))
                    .foregroundStyle(IronroadStyle.figure)
                Spacer()
                Text(destination.title.uppercased())
                    .font(IronroadStyle.gameFont(size: 21))
                    .foregroundStyle(IronroadStyle.cream)
                if destination != .settings {
                    Button { inbox.openInbox() } label: {
                        Image(systemName: "tray")
                            .frame(width: 44, height: 44)
                            .overlay(alignment: .topTrailing) {
                                if inbox.unseenCount > 0 { PhoneOutcomeCountBadge(count: inbox.unseenCount) }
                            }
                    }
                    .foregroundStyle(IronroadStyle.figure)
                    .accessibilityLabel("Workout outcomes")
                    .accessibilityIdentifier("phone.workout.inbox")
                    Button {
                        Task { await coordinator.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 44, height: 44)
                    }
                    .foregroundStyle(IronroadStyle.figure)
                    .accessibilityLabel("Refresh Stats and Workouts")
                    .accessibilityIdentifier("phone.workout.refresh")
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 52)
            .background(IronroadStyle.phoneRail)
    }

    private var navigationBar: some View {
            HStack(spacing: 0) {
                ForEach(PhoneWorkoutDestination.allCases) { target in
                    Button { destination = target } label: {
                        VStack(spacing: 1) {
                            Image(target.icon).resizable().scaledToFit().frame(width: 32, height: 32)
                            Text(target.title).font(IronroadStyle.gameFont(size: 18))
                        }
                        .foregroundStyle(destination == target ? IronroadStyle.figure : IronroadStyle.cream)
                        .frame(maxWidth: .infinity)
                        .frame(height: 60)
                        .background(destination == target ? IronroadStyle.phoneSelectedTile : .clear)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(target.accessibilityID)
                    .accessibilityAddTraits(destination == target ? .isSelected : [])
                }
            }
            .background(IronroadStyle.phoneRail)
    }

    @ViewBuilder
    private var content: some View {
        switch destination {
        case .stats:
            NavigationStack {
                PhoneSkillGridScreen(viewModel: coordinator.skills, settings: settings,
                    xpFinalizationRevision: inbox.canonicalRevision,
                    showsReadStatus: true,
                    refreshAction: { await coordinator.refresh() })
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
            }
            .id(settings.configurationVersion)
        case .workouts:
            PhoneAdventureLogScreen(settings: settings,
                xpFinalizationRevision: inbox.canonicalRevision,
                unseenOutcomeCount: inbox.unseenCount, openOutcomeInbox: { inbox.openInbox() },
                viewModel: coordinator.history, isWorkoutExperience: true,
                syncStatus: coordinator.syncStatus,
                refresh: { await coordinator.refresh() })
        case .settings:
            SettingsScreen(settings: settings, notifications: notifications,
                experience: experience, bodyMassStore: coordinator.bodyMass,
                refreshWorkoutProgress: { await coordinator.refresh() },
                onClose: { destination = .stats })
        }
    }

    private func routeStoredAction(_ outcome: ProgressionInboxItem) {
        switch outcome.presentation.actionIdentifier {
        case .viewLevels, .viewSkill: destination = .stats
        default: destination = .workouts
        }
    }
}

struct PhoneReadStatusView: View {
    let lastSuccessfulUpdate: Date?
    let isLoading: Bool
    let errorMessage: String?
    let cacheErrorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let lastSuccessfulUpdate {
                Text("Last updated \(lastSuccessfulUpdate.formatted(date: .abbreviated, time: .shortened))")
                    .accessibilityIdentifier("phone.workout.last-updated")
            } else {
                Text("Waiting for your workout progress.")
            }
            if isLoading { Text("Updating…") }
            if let errorMessage { Text(errorMessage).foregroundStyle(IronroadStyle.cream) }
            if let cacheErrorMessage { Text(cacheErrorMessage).foregroundStyle(IronroadStyle.cream) }
        }
        .font(.system(size: 12))
        .foregroundStyle(IronroadStyle.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.workout.read-status")
    }
}
