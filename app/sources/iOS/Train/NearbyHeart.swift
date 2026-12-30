import CoreBluetooth
import CryptoKit
import Foundation
import IronroadCore
import Observation
import SwiftUI

/// Passes the Watch's reading to the player's own iPad. It has no switch: it
/// starts by itself for a player who has a Watch and an iPad, and only then
/// does iOS ask about Bluetooth, once (Ollie, 30 December 2026).
@MainActor @Observable
final class NearbyHeart {
    @MainActor struct Services {
        /// Whose heart it is (`accountScope`).
        var player: () -> String
        /// Whether the server has Watch workouts switched on for this player.
        var partIsOn: () -> Bool
        var hasWatch: () -> Bool
        /// Whether an iPad of the player's has Ironroad. It makes a key of its own, which iCloud Keychain brings here.
        var hasPad: (_ player: String) -> Bool = { NearbyKeys.watch.read($0) != nil }
        var hasOwnWorkout: () -> Bool
        var keys: NearbyKeys = .keychain
        var bluetooth: () -> CBManagerAuthorization = { CBManager.authorization }
    }

    private(set) var isOn = false
    /// The player has said no to Bluetooth.
    private(set) var isRefused = false

    @ObservationIgnored private let services: Services
    @ObservationIgnored private let relay: NearbyRelay
    /// Whose readings are passed on now.
    @ObservationIgnored private var player: String?

    init(_ services: Services, watch: any BesideLink, radio: any NearbyRadio) {
        self.services = services
        relay = NearbyRelay(watch: watch, hasOwnWorkout: services.hasOwnWorkout, isAllowed: services.partIsOn,
                            key: { services.keys.read(services.player()) }, radio: radio)
        follow()
    }

    /// False takes it away again, and with it all of the iPhone's Bluetooth.
    static let isShown = true

    /// The app's own. Nil on an iPad, which only listens (`PadBesideLink`).
    static func make(settings: ConnectionSettings, store: LiveWorkoutStore, run: LiveRun?, watch: any BesideLink) -> NearbyHeart? {
        guard isShown, UIDevice.current.userInterfaceIdiom == .phone else { return nil }
        let services = Services(player: { settings.accountScope }, partIsOn: { store.parts[.watch] },
                                hasWatch: { settings.watchPresence?.isPaired == true },
                                hasOwnWorkout: {
                                    // As the link judges it: it takes no other workout while this iPhone has one,
                                    // or has one kept that is not taken up yet.
                                    store.workout != nil || run?.body != nil || WorkoutInHand(store: store, run: run).standing != .none
                                })
        return NearbyHeart(services, watch: watch, radio: BluetoothHost())
    }

    /// At launch, when the app comes to the front, and for another account.
    func follow() {
        let player = services.player()
        if self.player != player { end() }
        guard player != RecoveryEnergyScopeIdentity.unconfigured, services.partIsOn(), services.hasWatch(),
              services.keys.read(player) != nil || services.hasPad(player), services.keys.make(player) != nil else { return end() }
        begin(player)
    }

    private func begin(_ player: String) {
        self.player = player
        isOn = true
        isRefused = [.denied, .restricted].contains(services.bluetooth())
        relay.start()
    }

    private func end() {
        player = nil
        (isOn, isRefused) = (false, false)
        relay.stop()
    }
}

extension EnvironmentValues {
    /// Nil in the proofs and the tests of other screens.
    @Entry var nearbyHeart: NearbyHeart?
}

/// Looks again whenever something may have changed that only the system or
/// another device knows.
struct NearbyHeartUpkeep: ViewModifier {
    /// Nil on an iPad, which only listens.
    let heart: NearbyHeart?
    let settings: ConnectionSettings
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .environment(\.nearbyHeart, heart)
            .onChange(of: scenePhase) { if scenePhase == .active {
                heart?.follow()
                // iCloud may have brought an iPad's key since.
                settings.sendNearbyKeyToWatch()
            } }
            .onChange(of: settings.configurationVersion) { heart?.follow() }
    }
}
