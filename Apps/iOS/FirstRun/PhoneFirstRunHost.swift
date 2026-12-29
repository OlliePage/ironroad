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

/// Puts the first run over the app: on a new install, and its opening screens,
/// or all of it against a chosen server, whenever Settings asks for them. Its
/// Apple Health page comes by itself to somebody back on a device that has
/// nothing of theirs.
struct PhoneFirstRunHost: ViewModifier {
    enum Showing: Equatable { case firstRun, tour, joining(ServerWorld), returning }

    @ObservedObject var settings: ConnectionSettings
    /// Given the server to sign in to, when there is one.
    let services: (ServerWorld?) -> FirstRunServices
    /// Set while the welcome hides the game, so a keyboard cannot reach it either.
    @Binding var hidesGame: Bool
    /// Opens Settings › Connection at the setup code, for somebody who has one or
    /// whom the server will not let in, with what it said, if anything.
    let openConnection: (ServerWorld, String?) -> Void
    /// What Apple Health may count was never asked here (`CardioAwardStore`).
    let asksAboutHealth: Bool
    /// They have been. False when that could not be written down.
    let healthWasAsked: @MainActor () async -> Bool
    /// What is on show, with the services it began with: made afresh whenever
    /// the game behind redraws, they would lose a sign-in half way through.
    @State private var open: (showing: Showing, services: FirstRunServices)?
    /// Their answer is being written down, or could not be: then the next launch asks.
    @State private var isAnswering = false
    private var showing: Showing? { open?.showing }

    private var owesHealth: Bool {
        asksAboutHealth && open == nil && !isAnswering && !FirstRunLaunchPolicy.isDevelopment(ProcessInfo.processInfo.arguments)
    }

    private func show(_ showing: Showing) { open = (showing, services(showing.world)) }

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
                    PhoneFirstRunScreen(startingAt: showing == .returning ? .health
                                            : Self.start(waitingWords: showing == .tour ? nil : services.waitingWords()),
                                        isTourOnly: showing == .tour, isReturning: showing == .returning, services: services) { ending, problem in
                        // Also for whoever goes to Connection: with a setup code
                        // to fetch, the next launch must not start the welcome again.
                        // Nor for somebody new who signed in on the way.
                        if showing != .tour { Self.markCompleted(.standard) }
                        if showing != .tour, ending == .game {
                            isAnswering = true
                            Task { if await healthWasAsked() { isAnswering = false } }
                        }
                        open = nil
                        if ending == .connection, let world = showing.world { openConnection(world, problem) }
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: showing)
            .onChange(of: showing) { _, now in hidesGame = now != nil }
            .onChange(of: owesHealth, initial: true) { _, owes in if owes { show(.returning) } }
            // Somebody else has just signed in, from Settings.
            .onChange(of: settings.configurationVersion) {
                guard open == nil, settings.isSignedIn,
                      Self.opensOnLaunch(on: settings, defaults: .standard, arguments: ProcessInfo.processInfo.arguments) else { return }
                show(signedInWorld.map { Showing.joining($0) } ?? .firstRun)
            }
            // Not a task, which would let the game be seen before the welcome.
            .onAppear {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--ironroad-open=welcome") { show(.tour) }
                #endif
                if Self.opensOnLaunch(on: settings, defaults: .standard, arguments: ProcessInfo.processInfo.arguments) {
                    var atOnce = Transaction()
                    atOnce.disablesAnimations = true
                    withTransaction(atOnce) { show(signedInWorld.map { Showing.joining($0) } ?? .firstRun) }
                }
            }
    }

    /// The welcome goes on with the server somebody has signed in to.
    private var signedInWorld: ServerWorld? {
        settings.isSignedIn ? ServerWorld.world(matching: settings.serverURLString) : nil
    }

    /// Somebody already waiting to be let in has seen the opening screens.
    static func start(waitingWords: [String]?) -> FirstRunStep { waitingWords == nil ? .gate : .waiting }

    /// Asks what is saved, not whether it works: keys the server has refused,
    /// or that have lost their player's name, still belong to somebody playing.
    static func opensOnLaunch(on settings: ConnectionSettings, defaults: UserDefaults, arguments: [String],
                              isOpen: Bool = FirstRunLaunchPolicy.isOpen) -> Bool {
        opensOnLaunch(defaults: defaults, isConnected: !settings.isUnconnected,
                      isUnreadable: settings.isConnectionUnreadable, arguments: arguments, isOpen: isOpen)
    }

    static func opensOnLaunch(defaults: UserDefaults, isConnected: Bool, isUnreadable: Bool = false,
                              arguments: [String], isOpen: Bool = FirstRunLaunchPolicy.isOpen) -> Bool {
        switch FirstRunLaunchPolicy.shouldPresent(
            completedVersion: defaults.integer(forKey: FirstRunLaunchPolicy.completedKey),
            isConnected: isConnected, isUnreadable: isUnreadable, arguments: arguments, isOpen: isOpen) {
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
}

private extension PhoneFirstRunHost.Showing {
    /// The server to sign in to. The opening screens alone have none.
    var world: ServerWorld? {
        switch self {
        case .firstRun: .production
        case .tour, .returning: nil
        case .joining(let world): world
        }
    }
}
