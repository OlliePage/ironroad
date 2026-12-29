import CoreBluetooth
import CryptoKit
import Foundation
import IronroadCore
import Observation
import SwiftUI

/// "Heart rate on your iPad", in the iPhone's Settings: whether this iPhone
/// passes the Watch's reading to the player's own iPad. Off until they turn it
/// on, which makes the key and is the only moment Bluetooth is asked for.
@MainActor @Observable
final class NearbyHeart {
    @MainActor struct Services {
        /// Whose heart it is (`accountScope`).
        var player: () -> String
        /// Whether the server has Watch workouts switched on for this player.
        var partIsOn: () -> Bool
        var hasWatch: () -> Bool
        var hasOwnWorkout: () -> Bool
        var keys: NearbyKeys = .keychain
        var bluetooth: () -> CBManagerAuthorization = { CBManager.authorization }
        var defaults = UserDefaults.standard
    }

    private(set) var isOn = false
    /// The Keychain would not keep a key, so it stayed off.
    private(set) var hasFailed = false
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

    /// Whether an iPhone has the switch at all. False takes it away again, and with it all of the iPhone's Bluetooth.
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

    /// Whether Settings has the row. An iPad has no Watch, and so never has it.
    var isOffered: Bool { services.partIsOn() && services.hasWatch() }

    func turn(_ on: Bool) {
        let player = services.player()
        hasFailed = false
        if on {
            guard services.keys.make(player) != nil else {
                hasFailed = true
                return
            }
            services.defaults.set(true, forKey: Self.preference(player))
            begin(player)
        } else {
            services.defaults.removeObject(forKey: Self.preference(player))
            services.keys.delete(player)
            end()
        }
    }

    /// At launch, when the app comes to the front, and for another account. It
    /// never asks for Bluetooth: a switch that came with a backup to an iPhone
    /// that was not asked yet is off.
    func follow() {
        let player = services.player()
        if self.player != player { end() }
        let isAsked = self.player != nil || services.bluetooth() != .notDetermined
        // Turned off on another device, the key is gone from this one too.
        let isWanted = services.defaults.bool(forKey: Self.preference(player)) && services.keys.read(player) != nil
        if isWanted, isAsked, services.partIsOn() { begin(player) } else { end() }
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

    private static func preference(_ player: String) -> String { "ironroad.train.nearby-heart.\(player)" }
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

/// Its row in Settings.
struct SettingsNearbyHeartRow: View {
    let heart: NearbyHeart

    var body: some View {
        Toggle(isOn: Binding(get: { heart.isOn }, set: heart.turn)) {
            SettingsPreferenceLabel(title: WorkoutLogCopy.padHeart, detail: detail, icon: "heart")
        }
        .padding(.horizontal, 14).padding(.vertical, 15)
        .tint(IronroadStyle.phoneBronze)
        .accessibilityIdentifier("phone.settings.pad-heart")
    }

    private var detail: String {
        if heart.hasFailed { return WorkoutLogCopy.padHeartFailed }
        if heart.isRefused { return WorkoutLogCopy.bluetoothOff }
        return heart.isOn ? WorkoutLogCopy.padHeartOn : WorkoutLogCopy.padHeartOff
    }
}

#if DEBUG
extension TrainFixture.Board {
    var hasHeartSwitch: Bool { [.heartSwitchOff, .heartSwitchOn, .heartSwitchRefused].contains(self) }

    /// The switch as those boards have it. It reaches no Keychain and no Bluetooth.
    @MainActor
    func nearbyHeart() -> NearbyHeart? {
        @MainActor final class Silence: NearbyRadio {
            func start(_ hear: @escaping (NearbyEvent) -> Void) {}
            func stop() {}
            func send(_ pieces: [Data], to peer: UUID) {}
            func dismiss(_ peer: UUID) {}
        }
        guard hasHeartSwitch else { return nil }
        let key = SymmetricKey(size: .bits256), name = "ironroad-heart-switch", answer: CBManagerAuthorization = self == .heartSwitchRefused ? .denied : .allowedAlways
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let heart = NearbyHeart(.init(player: { "one" }, partIsOn: { true }, hasWatch: { true }, hasOwnWorkout: { false },
                                      keys: .init(read: { _ in key }, make: { _ in key }, delete: { _ in }), bluetooth: { answer }, defaults: defaults),
                                watch: ScriptedBesideLink(), radio: Silence())
        if self != .heartSwitchOff { heart.turn(true) }
        return heart
    }
}

/// For those boards' photographs: the row is further down than the list is high.
struct ShowsHeartSwitch: ViewModifier {
    func body(content: Content) -> some View {
        ScrollViewReader { scroll in
            content.task {
                guard TrainFixture.board?.hasHeartSwitch == true else { return }
                // The rows above it have their second lines by then.
                try? await Task.sleep(for: .seconds(1))
                scroll.scrollTo(SettingsRow.padHeart, anchor: .center)
            }
        }
    }
}
#endif
