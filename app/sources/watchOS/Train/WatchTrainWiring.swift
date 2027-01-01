import Combine
import Foundation
import IronroadCore
import SwiftUI

extension WatchTrain {
    /// Lifting, joined to the rest of the Watch app. It reads with the read
    /// key, and sends a finished workout with this Watch's own key and no other.
    static func live(settings: ConnectionSettings, notifications: WatchNotificationCoordinator, hub: WatchWorkoutHub) -> WatchTrain {
        let session = WatchWorkoutSession(), keys = WatchTrainKeys(settings: settings), haptics = SystemWatchHaptics()
        let alert = WatchRestAlert(local: LocalRestAlert(), isAwake: { session.state == .running })
        let store = LiveWorkoutStore(.init(
            client: { keys.client },
            scope: { settings.accountScope },
            energy: {
                let energy = settings.recoveryEnergySnapshot
                return energy.isFromAStore ? RecoveryEnergyXPCalculator.tier(for: energy.balance) : nil
            },
            restAlert: alert,
            // Lifting asks for no permission of its own. It uses what the player has allowed.
            askForAlerts: { notifications.authorizationState.permitsDelivery },
            trial: .shared))
        let train = WatchTrain(store: store, session: session, restAlert: alert, services: .init(
            scope: { settings.accountScope },
            haptic: haptics.play,
            claim: notifications.claimResult(workoutID:),
            release: notifications.releaseClaim(workoutID:),
            find: { await hub.results.find($0) },
            markSeen: { item in
                Task {
                    await notifications.wasShownElsewhere(item)
                    await hub.reread([.history, .skills, .results])
                }
            },
            read: { try? await keys.client?.workout(id: $0) },
            obstacle: { keys.obstacle },
            askForKey: { await keys.ask() }))
        train.run = WatchRun.live(settings: settings, notifications: notifications, hub: hub, session: session, keys: keys,
                                  isLifting: { [weak store] in store?.workout != nil })
        let pad = WatchPadWire(radio: BluetoothSeeker(NearbyService.pad), services: .init(key: { NearbyKeys.watch.read(settings.accountScope) }))
        train.lend(WatchWorkoutSession(), .init(isThisPlayers: { settings.phoneIsThisPlayers(saying: $0) }, haptic: haptics.play, trial: .shared, wire: settings,
                                                pad: pad))
        train.beside?.rowReturns = WatchRowReturns(identity: {
            guard settings.wardrobeScope != nil else { return nil }
            return ReadRequestIdentity.current(settings)
        }, read: { id in
            guard let client = keys.client else { throw SkillsAPIError.notConfigured }
            return try await client.rivalRowReceipt(runID: id)
        }, received: { [weak hub] in
            Task { await hub?.reread([.equipment, .bag]) }
        })
        pad.services.isHelping = { [weak train] in train?.beside?.isHelping == true }
        pad.services.begin = { [weak train] in await train?.beside?.asked($0, byPad: true) ?? false }
        pad.services.lost = { [weak train] in train?.beside?.padLost() }
        train.pad = pad
        notifications.isWorkoutOnScreen = { [weak train] in train?.isOnScreen == true && train?.isBusy == true }
        // A new connection is announced before it is in place.
        train.following = settings.objectWillChange.receive(on: DispatchQueue.main)
            .map { _ in keys.now }.prepend(keys.now).removeDuplicates().dropFirst()
            .sink { [weak train] _ in Task { await train?.connectionChanged() } }
        return train
    }
}

extension WatchRun {
    /// The same for a run. Its distance and heart rate are Apple's session's; where it went is only for the map in Health.
    static func live(settings: ConnectionSettings, notifications: WatchNotificationCoordinator, hub: WatchWorkoutHub,
                     session: WatchWorkoutSession, keys: WatchTrainKeys, isLifting: @escaping () -> Bool) -> WatchRun {
        let haptics = SystemWatchHaptics(), record = WatchTrialRecordSending(.shared) { settings.sendTrialRecord($0) }
        final class Place { weak var run: WatchRun? }
        let place = Place()
        let recorder = WatchRunRecorder(session: session) { place.run?.live.body.map { ($0.runID.uuidString.lowercased(), $0.clock.isPaused) } }
        let run = WatchRun(.init(
            client: { keys.client },
            haptic: haptics.play,
            find: { await hub.results.find($0) },
            markSeen: { item in
                Task {
                    await notifications.wasShownElsewhere(item)
                    await hub.reread([.history, .skills, .results])
                }
            },
            answer: { hub.questions.answer($0, $1, reloadEntry: {}) },
            obstacle: { keys.obstacle },
            sendRecord: record.send,
            isLifting: isLifting,
            healthIsOff: { WatchWorkoutSession.isRefused },
            medals: { settings.medalSwitches?.medals($0) ?? [] }), session: session, live: .init(
            client: { keys.client },
            scope: { settings.accountScope },
            recorder: recorder,
            distance: { kind, file in WatchDistanceSource(session: session, route: kind.isIndoor ? nil : WatchRouteReader(file: file)) },
            heart: { WatchHeartRateSource(session: session) },
            heartReference: { settings.heartReference?.scale },
            prepare: { kind in
                await session.ask(for: kind)
                if !kind.isIndoor { await WatchRouteReader.ask() }
            },
            timeAlert: WatchRestAlert(local: LocalRestAlert(request: TimeAlert.request, category: TimeAlert.category), isAwake: { session.state == .running }),
            claim: notifications.claimResult(workoutID:), release: notifications.releaseClaim(workoutID:),
            trial: .shared))
        place.run = run
        // Opened, the app may look before the iPhone can be sent anything.
        settings.phoneCanBeSentTo = { [weak run] in run?.sendRecord() }
        return run
    }
}

/// This Watch's own key, for what TRAIN sends.
@MainActor
final class WatchTrainKeys {
    struct Now: Equatable { let scope: String, key: String? }
    private enum Refusal: Equatable { case unknown(String), notAllowed(String) }

    private let settings: ConnectionSettings
    private var refusal: Refusal?

    init(settings: ConnectionSettings) { self.settings = settings }

    var now: Now { .init(scope: settings.accountScope, key: settings.watchWriteConfiguration?.key) }

    /// Without a key of its own it can still read. A workout then waits, whole, on the Watch.
    var client: SkillsAPIClient? {
        guard let read = settings.configuration else { return nil }
        let own = settings.watchWriteConfiguration
        return SkillsAPIClient(baseURL: read.url, readKey: read.key, appWriteKey: own?.key) { [weak self] request in
            let answer = try await URLSession.shared.serverData(for: request)
            if request.httpMethod == "POST", let own, let status = (answer.1 as? HTTPURLResponse)?.statusCode {
                await self?.note(status, own.key)
            }
            return answer
        }
    }

    /// Why a workout could not be sent, where that is not the signal. It only
    /// looks, because a page asks it each time it is drawn.
    var obstacle: WatchNotSent? {
        guard settings.watchGrantCanBeRead else { return .unreachable }
        guard let key = settings.watchWriteConfiguration?.key else {
            return switch settings.watchGrant?.changes {
            case .off: .changesOff
            case .unavailable: .notPossible
            case .on, nil: .noKey
            }
        }
        return switch refusal {
        case .unknown(key): .keyRefused
        case .notAllowed(key): .notAllowed
        default: nil
        }
    }

    /// The iPhone is asked where it could help. It is asked once a minute at most (`WatchGrantHolder.ask`).
    func ask() async {
        switch obstacle {
        case .noKey: await settings.requestWatchGrant(.none)
        case .keyRefused: await settings.requestWatchGrant(.refused)
        default: break
        }
    }

    private func note(_ status: Int, _ key: String) {
        refusal = switch status {
        case 401: .unknown(key)
        case 403: .notAllowed(key)
        default: nil
        }
    }
}
