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

/// What of the first run is on show, and whether there is a game behind it yet.
@MainActor
final class FirstRunStage: ObservableObject {
    @Published var open: (showing: PhoneFirstRunHost.Showing, services: FirstRunServices)? {
        didSet { if open == nil { hasGame = true } }
    }
    /// Nil until it is first asked.
    private var hasGame: Bool?

    /// Settled once, as the app opens and before there could be a game: later on
    /// the same question would find somebody signed in, with pages still to go.
    func buildsGame(unless opensOnLaunch: @autoclosure () -> Bool) -> Bool {
        if let hasGame { return hasGame }
        let isThere = !opensOnLaunch()
        hasGame = isThere
        return isThere
    }
}

/// The game behind the first run. An app that opens on the welcome has none until
/// the welcome lets go. One that was only out of sight would be at work as soon as
/// the player is let in, and its visitor, result or diary would come up over the
/// pages still to go: a full-screen page is not hidden with what opened it.
struct FirstRunGame: ViewModifier {
    @ObservedObject var stage: FirstRunStage
    let opensOnLaunch: () -> Bool

    func body(content: Content) -> some View {
        ZStack {
            // Fills the screen while there is nothing else.
            Color.clear
            if stage.buildsGame(unless: opensOnLaunch()) {
                content
                    // Opened again from Settings, the welcome only covers the
                    // game, which is as it was afterwards.
                    .opacity(stage.open == nil ? 1 : 0)
                    .allowsHitTesting(stage.open == nil)
                    // Whole at once, and the welcome fades away from over it.
                    .transition(.identity)
            }
        }
    }
}

/// Puts the first run over the app: on a new install, and its opening screens,
/// or all of it against a chosen server, whenever Settings asks for them.
struct PhoneFirstRunHost: ViewModifier {
    enum Showing: Equatable { case firstRun, tour, joining(ServerWorld) }

    @ObservedObject var settings: ConnectionSettings
    /// Given the server to sign in to, when there is one.
    let services: (ServerWorld?) -> FirstRunServices
    /// Set while the welcome hides the game, so a keyboard cannot reach it either.
    @Binding var hidesGame: Bool
    /// Opens Settings › Connection at the setup code, for somebody who has one or
    /// whom the server will not let in, with what it said, if anything.
    let openConnection: (ServerWorld, String?) -> Void
    /// What is on show, with the services it began with: made afresh whenever
    /// the game behind redraws, they would lose a sign-in half way through.
    private var open: (showing: Showing, services: FirstRunServices)? {
        get { stage.open }
        nonmutating set { stage.open = newValue }
    }
    @StateObject private var stage = FirstRunStage()
    private var showing: Showing? { open?.showing }

    private func show(_ showing: Showing) { open = (showing, services(showing.world)) }

    func body(content: Content) -> some View {
        content
            .modifier(FirstRunGame(stage: stage, opensOnLaunch: { opensOnWelcome }))
            .background(IronroadStyle.background.ignoresSafeArea())
            .environment(\.openWelcome, { show(.tour) })
            .environment(\.joinAsNewPlayer, { show(.joining($0)) })
            .overlay {
                if let (showing, services) = open {
                    PhoneFirstRunScreen(startingAt: Self.start(waitingWords: showing == .tour ? nil : services.waitingWords()),
                                        isTourOnly: showing == .tour, services: services) { ending, problem in
                        // Also for whoever goes to Connection: with a setup code
                        // to fetch, the next launch must not start the welcome again.
                        // Nor for somebody new who signed in on the way.
                        if showing != .tour { Self.markCompleted(.standard) }
                        open = nil
                        if ending == .connection, let world = showing.world { openConnection(world, problem) }
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: showing)
            .onChange(of: showing) { _, now in hidesGame = now != nil }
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
                if !stage.buildsGame(unless: opensOnWelcome), open == nil {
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

    private var opensOnWelcome: Bool {
        Self.opensOnLaunch(on: settings, defaults: .standard, arguments: ProcessInfo.processInfo.arguments)
    }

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
        case .tour: nil
        case .joining(let world): world
        }
    }
}
