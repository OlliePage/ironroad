import Foundation
import IronroadCore
import UIKit

/// What giving Ironroad a Hevy key came to.
enum FirstRunHevyResult: Equatable {
    case connected(FirstRunHevyConnection)
    case refused
    case failed(String)
}

/// The player's newest Hevy workout, named to prove the link works.
struct FirstRunHevyConnection: Equatable {
    let title: String
    /// "Today", "Friday", "3 Jan".
    let whenDone: String

    init(title: String, whenDone: String) {
        self.title = title
        self.whenDone = whenDone
    }

    init(newest: HevyConnectionPayload.Newest?, now: Date = Date()) {
        self.init(title: newest?.title ?? HevyConnectionCopy.nothingYet,
                  whenDone: newest.map { WorkoutLogCopy.dayDone($0.endedAt, now: now) } ?? HevyConnectionCopy.nextCounts)
    }
}

/// Everything the first run does outside its own screens. The app gives it the
/// real stores; the review gives it stand-ins that send nothing.
@MainActor
struct FirstRunServices {
    var facts: () -> FirstRunFacts
    /// The words a phone that is already waiting was given.
    var waitingWords: () -> [String]?
    var signIn: () async -> FirstRunSignInResult
    /// What to start the player's name with, if there is anything.
    var suggestedName: () -> String?
    /// Nil once everybody else sees it; otherwise what to say.
    var saveName: (String) async -> String?
    /// Nil when the weight is recorded or safely queued; otherwise what to say.
    var saveWeight: (Double) async -> String?
    var connectHevy: (String) async -> FirstRunHevyResult
    var copiedKey: () -> String?
    var turnOnHealth: ([FirstRunHealthSource]) async -> Void
    var turnOnAlerts: () async -> Void
    /// Asks iOS itself: until the app has, it takes every player for undecided.
    var areAlertsUndecided: () async -> Bool = { true }
    var session: () -> FirstRunSession?
    /// Asks the server for whatever it has not said of the player yet. A page
    /// that hangs on it is passed over while nobody knows, for good.
    var askAgain: @MainActor () async -> Void = {}
}

extension FirstRunServices {
    /// Hevy's own page where a Pro member makes a key.
    static let hevyKeyPage = URL(string: "https://hevy.com/settings?developer")!

    /// The app's real stores. Signing in is offered only with a server to sign
    /// in to, and Hevy only by a server that takes players' keys.
    static func live(settings: ConnectionSettings, joining: FirstRunJoining?, bodyMass: PhoneBodyMassStore,
                     notifications: PhoneNotificationCoordinator, cardio: CardioAwardStore,
                     prayer: PrayerAwardStore, energy: RecoveryEnergyStore,
                     bodyMassSync: BodyMassHealthSyncStore, hevy: PhoneHevyConnectionStore, friends: FriendsStore) -> FirstRunServices {
        let newestSession: () -> FirstRunSession? = {
            notifications.inbox.items.compactMap(\.workoutOutcome)
                .max { $0.occurredAt < $1.occurredAt }
                .flatMap(FirstRunSession.init(outcome:))
        }
        let askAgain: @MainActor () async -> Void = { await Self.askAgain(hevy: hevy, bodyMass: bodyMass, friends: friends) }
        return FirstRunServices(
            facts: {
                let session = newestSession()
                return FirstRunFacts(
                    isConnected: joining?.isIn ?? (settings.configuration != nil),
                    offersSignIn: joining != nil,
                    needsName: friends.friends.map { $0.name == nil } ?? false,
                    needsWeight: bodyMass.hasNoneRecorded,
                    liftsCount: session != nil,
                    alertsUndecided: notifications.authorizationState == .notDetermined,
                    hasSession: session != nil)
                    .with(hevy: hevy.state)
            },
            waitingWords: { joining?.waitingWords },
            signIn: {
                guard let joining else { return .cancelled }
                let result = await joining.ask()
                // Whether to ask their name and weight is the new player's own answer.
                if result == .letIn {
                    async let everybody: Void = friends.refresh()
                    async let theirHevy: Void = hevy.refresh()
                    await bodyMass.refresh()
                    // The game behind may have asked at the same moment, and
                    // then only the later of the two is listened to.
                    if bodyMass.snapshot == nil, bodyMass.readError == nil { await bodyMass.refresh() }
                    _ = await (everybody, theirHevy)
                    // What did not answer has until its page is reached.
                    Task { await askAgain() }
                }
                return result
            },
            suggestedName: { friends.friends?.suggestedName },
            saveName: { await friends.setName($0).map(FriendsCopy.problem) },
            saveWeight: { await saveWeight($0, in: bodyMass) },
            connectHevy: { key in
                switch await hevy.connect(key: key) {
                case .connected(let answer): .connected(.init(newest: answer.newest))
                case .refused: .refused
                case .failed(let message): .failed(message)
                }
            },
            copiedKey: { UIPasteboard.general.string },
            turnOnHealth: { sources in
                // One Apple sheet for everything chosen, then each store is
                // switched on as Settings would, so none asks again.
                try? await HealthKitFirstRunAuthorizer.requestRead(for: sources)
                for source in sources {
                    switch source {
                    case .activity: await cardio.setEnabled(true)
                    case .mindful: await prayer.enable()
                    case .sleep: await energy.setSleepRecoveryEnabled(true)?.value
                    case .weighIns: await bodyMassSync.setEnabled(true)
                    }
                }
            },
            turnOnAlerts: { await notifications.requestPermissionFromUser() },
            areAlertsUndecided: { await SystemPhoneNotificationCenter().authorizationState() == .notDetermined },
            session: newestSession,
            askAgain: askAgain)
    }

    /// One after another, as nothing waits for it. What is known is not asked for.
    static func askAgain(hevy: PhoneHevyConnectionStore, bodyMass: PhoneBodyMassStore, friends: FriendsStore) async {
        if hevy.payload == nil { await hevy.refresh() }
        if bodyMass.snapshot == nil, bodyMass.readError != .neverGiven { await bodyMass.refresh() }
        if friends.friends == nil { await friends.refresh() }
    }

    /// A reading the server has not had yet is kept and sent again by the
    /// store, so only one it refused, or one that could not be kept, stops the
    /// player here.
    static func saveWeight(_ kilograms: Double, in store: PhoneBodyMassStore,
                           measuredAt: Date = Date()) async -> String? {
        await store.save(kilograms: kilograms, measuredAt: measuredAt)
        if let message = store.storageErrorMessage { return message }
        guard let error = store.writeError else { return nil }
        if store.canDiscardRejectedReading { store.discardRejectedReading() }
        return store.pending == nil ? error.errorDescription : nil
    }
}

private extension FirstRunFacts {
    /// Hevy is offered until a key works, and once one does their lifts count.
    func with(hevy: HevyConnectionPayload.State?) -> Self {
        var facts = self
        facts.offersHevy = hevy == .notConnected || hevy == .refused
        facts.liftsCount = facts.liftsCount || hevy == .connected
        return facts
    }
}
