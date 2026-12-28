import SwiftUI

private struct OpenWelcomeKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

private struct JoinAsNewPlayerKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable (ServerWorld) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Plays the four opening screens again (Settings, "See the welcome").
    var openWelcome: @MainActor @Sendable () -> Void {
        get { self[OpenWelcomeKey.self] }
        set { self[OpenWelcomeKey.self] = newValue }
    }

    /// Plays the whole first run against a server, as somebody new would meet
    /// it (Developer settings, "Play as a new player").
    var joinAsNewPlayer: @MainActor @Sendable (ServerWorld) -> Void {
        get { self[JoinAsNewPlayerKey.self] }
        set { self[JoinAsNewPlayerKey.self] = newValue }
    }
}

/// Puts the first run over the app: on a new install once
/// `FirstRunLaunchPolicy.isOpen`, and its opening screens, or all of it against
/// a chosen server, whenever Settings asks for them.
struct PhoneFirstRunHost: ViewModifier {
    /// `alerts` is that one screen, after the first session of a player whose
    /// welcome ended before they had one.
    enum Showing: Equatable { case firstRun, tour, joining(ServerWorld), alerts }

    @ObservedObject var settings: ConnectionSettings
    /// Given the server to sign in to, when there is one.
    let services: (ServerWorld?) -> FirstRunServices
    /// Set while the welcome hides the game, so a keyboard cannot reach it either.
    @Binding var hidesGame: Bool
    /// A session has been scored and nothing else is on screen.
    let mayAskForAlerts: Bool
    /// What is on show, with the services it began with: made afresh whenever
    /// the game behind redraws, they would lose a sign-in half way through.
    @State private var open: (showing: Showing, services: FirstRunServices)?
    private var showing: Showing? { open?.showing }

    private func show(_ showing: Showing) {
        var services = self.services(showing.world)
        // The session has just been celebrated, so its page does not follow.
        if showing == .alerts { services.facts = { FirstRunFacts(isConnected: true) } }
        open = (showing, services)
    }

    func body(content: Content) -> some View {
        content
            // The game waits out of sight, so nothing of it can be touched or
            // found behind the first run, and is as it was afterwards.
            .opacity(showing == nil ? 1 : 0)
            .background(IronroadStyle.background.ignoresSafeArea())
            .environment(\.openWelcome, { show(.tour) })
            .environment(\.joinAsNewPlayer, { show(.joining($0)) })
            .overlay {
                if let (showing, services) = open {
                    PhoneFirstRunScreen(startingAt: showing == .alerts
                                            ? .alerts : Self.start(waitingWords: showing == .tour ? nil : services.waitingWords()),
                                        isTourOnly: showing == .tour, services: services) {
                        if showing == .firstRun {
                            Self.markCompleted(.standard)
                            Self.keepAlertsForLater(services.facts(), in: .standard)
                        }
                        open = nil
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: showing)
            .onChange(of: showing) { _, now in hidesGame = now != nil }
            .task(id: mayAskForAlerts && showing == nil) {
                guard mayAskForAlerts, showing == nil, Self.owesAlerts(.standard) else { return }
                // Whatever else the session brought comes up first, and puts this off.
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                let isUndecided = await services(nil).areAlertsUndecided()
                guard !Task.isCancelled, Self.takeAlerts(.standard), isUndecided else { return }
                show(.alerts)
            }
            .task {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--ironroad-open=welcome") { show(.tour) }
                #endif
                if Self.opensOnLaunch(defaults: .standard, isConnected: settings.configuration != nil,
                                      arguments: ProcessInfo.processInfo.arguments) {
                    show(.firstRun)
                }
            }
    }

    /// Somebody already waiting to be let in has seen the opening screens.
    static func start(waitingWords: [String]?) -> FirstRunStep { waitingWords == nil ? .gate : .waiting }

    static func opensOnLaunch(defaults: UserDefaults, isConnected: Bool, arguments: [String],
                              isOpen: Bool = FirstRunLaunchPolicy.isOpen) -> Bool {
        switch FirstRunLaunchPolicy.shouldPresent(
            completedVersion: defaults.integer(forKey: FirstRunLaunchPolicy.completedKey),
            isConnected: isConnected, arguments: arguments, isOpen: isOpen) {
        case .present: return true
        case .skip: return false
        case .markCompletedAndSkip:
            markCompleted(defaults)
            return false
        }
    }

    static func markCompleted(_ defaults: UserDefaults) {
        defaults.set(FirstRunLaunchPolicy.currentVersion, forKey: FirstRunLaunchPolicy.completedKey)
    }

    /// With no session yet the welcome passed over the alerts, which then had
    /// nothing to say. They are asked about once, after the first.
    static func keepAlertsForLater(_ facts: FirstRunFacts, in defaults: UserDefaults) {
        defaults.set(facts.alertsUndecided && !facts.liftsCount, forKey: FirstRunLaunchPolicy.alertsKey)
    }

    static func owesAlerts(_ defaults: UserDefaults) -> Bool { defaults.bool(forKey: FirstRunLaunchPolicy.alertsKey) }

    /// True once.
    static func takeAlerts(_ defaults: UserDefaults) -> Bool {
        guard owesAlerts(defaults) else { return false }
        defaults.removeObject(forKey: FirstRunLaunchPolicy.alertsKey)
        return true
    }
}

private extension PhoneFirstRunHost.Showing {
    var world: ServerWorld? { if case .joining(let world) = self { world } else { nil } }
}
