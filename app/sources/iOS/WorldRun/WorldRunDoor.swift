import SwiftUI

/// The way in to the measured run of the closed world. No page shows it: a
/// build from TestFlight takes no launch arguments, so it is a link,
/// `ironroad://world-run`, typed by whoever has been told of it. All of
/// `WorldRun` goes before the app is offered to everybody.
@MainActor
@Observable
final class WorldRunDoor {
    static let shared = WorldRunDoor()

    var isOpen = CommandLine.arguments.contains(WorldRunDoor.argument)

    nonisolated static let argument = "--ironroad-world-run"

    /// A run of half a minute, to see that the run itself works.
    static var plan: WorldRunPlan {
        #if DEBUG
            CommandLine.arguments.contains("--ironroad-world-run-short") ? .short : .full
        #else
            .full
        #endif
    }

    func open(_ url: URL) -> Bool {
        guard Self.accepts(url) else { return false }
        isOpen = true
        return true
    }

    nonisolated static func accepts(_ url: URL) -> Bool { url.scheme == "ironroad" && url.host() == "world-run" }
}

/// The run stands in front of the whole app, which is not drawn meanwhile.
struct WorldRunCover: ViewModifier {
    private var door: WorldRunDoor { .shared }

    func body(content: Content) -> some View {
        content
            .opacity(door.isOpen ? 0 : 1)
            .overlay {
                if door.isOpen {
                    if #available(iOS 27.0, *) {
                        WorldRunScreen { door.isOpen = false }
                    } else {
                        Button("The 3D road needs iOS 27. Close") { door.isOpen = false }
                            .buttonStyle(SettingsButtonStyle())
                            .padding(24)
                    }
                }
            }
    }
}
