import Foundation
import IronroadCore

/// What giving Ironroad a Hevy key came to.
enum FirstRunHevyResult: Equatable {
    case connected(FirstRunHevyConnection)
    case refused
    case failed(String)
}

/// The player's newest Hevy workout, named to prove the link works.
struct FirstRunHevyConnection: Equatable {
    let title: String
    let day: String
}

/// Everything the first run does outside its own screens. The app gives it the
/// real stores; the review gives it stand-ins that send nothing.
@MainActor
struct FirstRunServices {
    var facts: () -> FirstRunFacts
    /// The words a phone that is already waiting was given.
    var waitingWords: () -> [String]?
    var signIn: () async -> FirstRunSignInResult
    /// Where the privacy policy is on the web. With no address there is no
    /// link, rather than one that opens nothing.
    var privacyPolicy: URL?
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
    var session: () -> FirstRunSession?
}

extension FirstRunServices {
    /// Hevy's own page where a Pro member makes a key.
    static let hevyKeyPage = URL(string: "https://hevy.com/settings?developer")!

    /// The app's real stores. Signing in is offered only with a server to sign
    /// in to, and Hevy keys are not offered yet (`FirstRunFacts.offersHevy`):
    /// `sh-onboarding` lists what turns each on.
    static func live(settings: ConnectionSettings, joining: FirstRunJoining?, bodyMass: PhoneBodyMassStore,
                     notifications: PhoneNotificationCoordinator, cardio: CardioAwardStore,
                     prayer: PrayerAwardStore, energy: RecoveryEnergyStore,
                     bodyMassSync: BodyMassHealthSyncStore, friends: FriendsStore) -> FirstRunServices {
        let newestSession: () -> FirstRunSession? = {
            notifications.inbox.items.compactMap(\.workoutOutcome)
                .max { $0.occurredAt < $1.occurredAt }
                .flatMap(FirstRunSession.init(outcome:))
        }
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
            },
            waitingWords: { joining?.waitingWords },
            signIn: {
                guard let joining else { return .cancelled }
                let result = await joining.ask()
                // Whether to ask their name and weight is the new player's own answer.
                if result == .letIn {
                    async let everybody: Void = friends.refresh()
                    await bodyMass.refresh()
                    // The game behind may have asked at the same moment, and
                    // then only the later of the two is listened to.
                    if bodyMass.snapshot == nil, bodyMass.readError == nil { await bodyMass.refresh() }
                    await everybody
                }
                return result
            },
            privacyPolicy: nil,
            suggestedName: { friends.friends?.suggestedName },
            saveName: { await friends.setName($0).map(FriendsCopy.problem) },
            saveWeight: { await saveWeight($0, in: bodyMass) },
            connectHevy: { _ in .refused },
            copiedKey: { nil },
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
            session: newestSession)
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
