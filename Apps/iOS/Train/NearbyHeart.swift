import CoreBluetooth
import Foundation
import IronroadCore
import Observation
import SwiftUI

/// "Heart rate on your iPad", in the iPhone's Settings: whether this iPhone
/// passes the Watch's reading to the player's own iPad. Off until they turn it
/// on, which makes the key and is the only moment Bluetooth is asked for.
@MainActor @Observable
final class NearbyHeart {
    struct Services {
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

    /// Whether Settings has the row. An iPad has no Watch, and so never has it.
    var isOffered: Bool { services.partIsOn() && services.hasWatch() }
    var isRefused: Bool { isOn && [.denied, .restricted].contains(services.bluetooth()) }

    func turn(_ on: Bool) {
        let player = services.player()
        hasFailed = false
        if on {
            guard services.keys.make(player) != nil else { return hasFailed = true }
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
        relay.start()
    }

    private func end() {
        player = nil
        isOn = false
        relay.stop()
    }

    private static func preference(_ player: String) -> String { "ironroad.train.nearby-heart.\(player)" }
}

extension EnvironmentValues {
    /// Nil in the proofs and the tests of other screens.
    @Entry var nearbyHeart: NearbyHeart?
}

/// Its row in Settings.
struct SettingsNearbyHeartRow: View {
    let heart: NearbyHeart
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Toggle(isOn: Binding(get: { heart.isOn }, set: heart.turn)) {
            SettingsPreferenceLabel(title: WorkoutLogCopy.padHeart, detail: detail, icon: "heart")
        }
        .padding(.horizontal, 14).padding(.vertical, 15)
        .tint(IronroadStyle.phoneBronze)
        .accessibilityIdentifier("phone.settings.pad-heart")
        // The player may have been to iOS's own Settings and back.
        .onChange(of: scenePhase) { if scenePhase == .active { heart.follow() } }
    }

    private var detail: String {
        if heart.hasFailed { return WorkoutLogCopy.padHeartFailed }
        if heart.isRefused { return WorkoutLogCopy.bluetoothOff }
        return heart.isOn ? WorkoutLogCopy.padHeartOn : WorkoutLogCopy.padHeartOff
    }
}
