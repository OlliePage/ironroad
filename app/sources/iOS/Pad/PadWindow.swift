import HealthKitUI
import SwiftUI
import UIKit

/// The iPad's window: one of them, never smaller than an iPhone, with the
/// system's own buttons kept above the rail rather than over it.
final class IronroadSceneDelegate: NSObject, UIWindowSceneDelegate {
    static let smallestWindow = CGSize(width: 375, height: 667)

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        (scene as? UIWindowScene)?.sizeRestrictions?.minimumSize = Self.smallestWindow
        if let item = options.shortcutItem { PhoneIconShortcutRouter.shared.open(item) }
        // Apple opens the app again after a crash in the middle of a run, perhaps unseen.
        if #available(iOS 26.0, *), options.shouldHandleActiveWorkoutRecovery { Task { await RunRecording.current?.load() } }
    }

    /// A line of the icon's menu, pressed while the app is open. With it closed the line comes with the window, above.
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        completionHandler(PhoneIconShortcutRouter.shared.open(shortcutItem))
    }

    @available(iOS 26.0, *)
    func preferredWindowingControlStyle(for scene: UIWindowScene) -> UIWindowScene.WindowingControlStyle { .minimal }
}

/// What a keyboard asks of the shell. The menu writes a request and the root
/// screen answers it, so neither has to hold the other.
@MainActor @Observable
final class ShellKeyboard {
    enum Action: Equatable { case open(ShellDestination), refresh }
    struct Request: Equatable { let number: Int; let action: Action }

    private(set) var request: Request?
    /// The tabs that would answer now: none while a result, a visitor or the
    /// welcome fills the window.
    var available: Set<ShellDestination> = []
    /// Set by the root beside `available`: the menu numbers Train only once it is there.
    var showsTrain = false

    func ask(_ action: Action) {
        if case .open(let tab) = action, !available.contains(tab) { return }
        guard !available.isEmpty else { return }
        request = Request(number: (request?.number ?? 0) + 1, action: action)
    }
}

/// Command 1 to 9 for the tabs in the rail's order, Command-comma for
/// Settings and Command-R to refresh.
struct ShellCommands: Commands {
    let keyboard: ShellKeyboard

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings") { keyboard.ask(.open(.settings)) }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(!keyboard.available.contains(.settings))
        }
        CommandMenu("Go") {
            ForEach(ShellDestination.shortcuts(showsTrain: keyboard.showsTrain), id: \.tab) { shortcut in
                Button(shortcut.tab.title) { keyboard.ask(.open(shortcut.tab)) }
                    .keyboardShortcut(KeyEquivalent(shortcut.key), modifiers: .command)
                    .disabled(!keyboard.available.contains(shortcut.tab))
            }
            Divider()
            Button("Refresh") { keyboard.ask(.refresh) }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(keyboard.available.isEmpty)
        }
    }
}
