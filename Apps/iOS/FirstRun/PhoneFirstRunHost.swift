import SwiftUI

private struct OpenWelcomeKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

extension EnvironmentValues {
    /// Plays the four opening screens again (Settings, "See the welcome").
    var openWelcome: @MainActor @Sendable () -> Void {
        get { self[OpenWelcomeKey.self] }
        set { self[OpenWelcomeKey.self] = newValue }
    }
}

/// Puts the first run over the app: on a new install once
/// `FirstRunLaunchPolicy.isOpen`, and its opening screens whenever Settings
/// asks for them.
struct PhoneFirstRunHost: ViewModifier {
    enum Showing { case firstRun, tour }

    @ObservedObject var settings: ConnectionSettings
    let services: () -> FirstRunServices
    /// Set while the welcome hides the game, so a keyboard cannot reach it either.
    @Binding var hidesGame: Bool
    @State private var showing: Showing?

    func body(content: Content) -> some View {
        content
            // The game waits out of sight, so nothing of it can be touched or
            // found behind the first run, and is as it was afterwards.
            .opacity(showing == nil ? 1 : 0)
            .background(IronroadStyle.background.ignoresSafeArea())
            .environment(\.openWelcome, { showing = .tour })
            .overlay {
                if let showing {
                    PhoneFirstRunScreen(isTourOnly: showing == .tour, services: services()) {
                        if showing == .firstRun { Self.markCompleted(.standard) }
                        self.showing = nil
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: showing)
            .onChange(of: showing) { _, now in hidesGame = now != nil }
            .task {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--ironroad-open=welcome") { showing = .tour }
                #endif
                if Self.opensOnLaunch(defaults: .standard, isConnected: settings.configuration != nil,
                                      arguments: ProcessInfo.processInfo.arguments) {
                    showing = .firstRun
                }
            }
    }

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
}
