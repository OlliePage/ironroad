import Combine
import Foundation
import IronroadCore
import Testing

@testable import Ironroad

@Suite("Signing in and out on the iPhone")
@MainActor
struct PhoneSignInTests {
    private static let address = ServerWorld.production.defaultURLString
    private static let tag = String(repeating: "ab", count: 32)
    private static let otherTag = String(repeating: "cd", count: 32)

    /// One phone: its Keychain and saved settings outlive any one launch.
    private final class Phone {
        final class Keychain: @unchecked Sendable {
            var profile: Data?
            var items: [String: Data] = [:]
            var refuses = false
            var isLocked = false
        }

        let keychain = Keychain()
        let suite = "PhoneSignInTests." + UUID().uuidString
        var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PhoneSignInTests-" + UUID().uuidString, isDirectory: true)

        deinit {
            UserDefaults.standard.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }

        /// A file of this player's, as a workout that has not been sent has it.
        func draft(_ scope: String) -> URL {
            folder.appendingPathComponent("Train/\(SHA256.hexDigest(Array(scope.utf8)))/unsent-1.json")
        }

        /// The same for a page's saved copy, which nobody would miss.
        func copy(_ scope: String) -> URL {
            folder.appendingPathComponent("ReadSnapshots/skills-\(SHA256.hexDigest(Array(scope.utf8))).json")
        }

        /// What was written down about workouts for mending the app, whoever's they were.
        var trialRecord: URL { folder.appendingPathComponent("Train/Ironroad trial record.txt") }

        func write(_ url: URL) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: url)
        }

        func has(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

        @MainActor func launch(bundled: ServerWorldCredentials? = nil) -> ConnectionSettings {
            let keychain = keychain
            return ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: true,
                bundledCredentials: { $0 == .production ? bundled : nil },
                phoneProfileLoader: {
                    keychain.isLocked ? .unavailable(errSecInteractionNotAllowed) : keychain.profile.map { .found($0) } ?? .missing
                },
                phoneProfileWriter: { if keychain.refuses { return errSecDecode }; keychain.profile = $0; return errSecSuccess },
                keychainItems: .init(load: { keychain.items[$0] }, store: { keychain.items[$1] = $0; return errSecSuccess }),
                playersFolder: folder)
        }
    }

    /// The server's side: who the next note is for, and whether it answers.
    private actor Server {
        enum Next { case waiting, tag(String), refusal(String) }
        private var next: [Next]
        private var isReachable = true
        private var made = 0
        /// A key that is refused is refused everywhere in the process, so a test that must not hear of another's has a name of its own in them.
        private let name: String
        private(set) var signedOut: [String] = []
        /// The keys that asked for their account to be deleted, and what they are
        /// told. With nothing to tell, the answer is lost on its way.
        private(set) var askedToDelete: [String] = []
        private var deletion: (status: Int, body: String)? = (202, #"{"schemaVersion":1,"status":"deleting","appleHasForgotten":true}"#)

        init(_ next: [Next], name: String = "") { (self.next, self.name) = (next, name) }
        func answerDeletion(_ status: Int?, _ code: String = "") {
            deletion = status.map { ($0, #"{"error":{"code":"\#(code)","message":"No."}}"#) }
        }
        func reach(_ reachable: Bool) { isReachable = reachable }

        func answer(_ path: String, key: String?) throws -> (status: Int, body: Data) {
            guard isReachable else { throw URLError(.notConnectedToInternet) }
            switch path {
            case "/auth/apple/challenge":
                return (200, Data(#"{"schemaVersion":1,"nonce":"n","ticket":"t"}"#.utf8))
            case "/auth/apple/sign-in":
                let tag: String
                switch next.removeFirst() {
                case .tag(let theirs): tag = theirs
                case .refusal(let code): return (503, Data(#"{"error":{"code":"\#(code)","message":"No."}}"#.utf8))
                case .waiting: return (202, Data(#"{"schemaVersion":1,"status":"waiting","words":["amber","otter"]}"#.utf8))
                }
                made += 1
                return (200, Data((#"{"schemaVersion":1,"status":"signedIn","accountTag":"\#(tag)","#
                    + #""readKey":"irk1_read\#(name)\#(made)","appWriteKey":"irk1_app\#(name)\#(made)","notificationWriteKey":"irk1_notice\#(name)\#(made)"}"#).utf8))
            case "/account/delete":
                askedToDelete.append(key ?? "")
                guard let deletion else { throw URLError(.networkConnectionLost) }
                return (deletion.status, Data(deletion.body.utf8))
            default:
                signedOut.append(key ?? "")
                return (204, Data())
            }
        }
    }

    private func signIn(_ settings: ConnectionSettings, _ server: Server, on phone: Phone, hasLeftApple: Bool = false,
                        canBeDeleted: Bool? = true,
                        askApple: @escaping @MainActor (String) async throws -> AppleNote = { _ in
                            AppleNote(identityToken: "note", user: "apple-user")
                        }) -> PhoneSignIn {
        PhoneSignIn(settings: settings, services: .init(askApple: askApple, hasLeftApple: { _ in hasLeftApple },
            post: { _ in { path, _, key in try await server.answer(path, key: key) } },
            canBeDeleted: { _, _ in
                guard let canBeDeleted else { throw URLError(.notConnectedToInternet) }
                return canBeDeleted
            }), defaults: phone.defaults)
    }

    private let shared = ServerWorldCredentials(urlString: address, readKey: "shared-read", appWriteKey: "shared-app",
                                                notificationWriteKey: "shared-notice")

    private func save(_ credentials: ServerWorldCredentials, in settings: ConnectionSettings) {
        #expect(settings.save(serverURLString: credentials.urlString, readKey: credentials.readKey,
            appWriteKey: credentials.appWriteKey, notificationWriteKey: credentials.notificationWriteKey,
            accountTag: nil, appleUserID: nil))
        settings.remember(credentials, for: .production)
    }

    @Test("A waiting phone keeps its words through a relaunch, and is let in on the next tap")
    func waitsThenPlays() async {
        let phone = Phone()
        let server = Server([.waiting, .tag(Self.tag)])
        let first = phone.launch()
        #expect(await signIn(first, server, on: phone).signIn(to: .production) == .waiting(["amber", "otter"]))
        #expect(first.configuration == nil)

        let relaunched = phone.launch()
        let again = signIn(relaunched, server, on: phone)
        #expect(again.waitingWords(for: .production) == ["amber", "otter"])
        #expect(again.waitingWords(for: .dev) == nil)
        #expect(await again.signIn(to: .production) == .signedIn)
        #expect(again.waitingWords(for: .production) == nil)
        #expect(relaunched.isSignedIn)
        #expect(relaunched.configuration?.key == "irk1_read1")

        let later = phone.launch()
        #expect(later.isSignedIn)
        #expect(later.accountTag == Self.tag)
        #expect(later.appleUserID == "apple-user")
    }

    #if os(iOS)
        @Test("The first run signs in to the test server over the owner's own connection, which can be gone back to")
        func joinsAsNewPlayer() async {
            let phone = Phone()
            let settings = phone.launch()
            save(shared, in: settings)
            let joining = FirstRunJoining(world: .dev, settings: settings,
                                          signIn: signIn(settings, Server([.waiting, .tag(Self.otherTag)]), on: phone))
            #expect(!joining.isIn && joining.waitingWords == nil)

            #expect(await joining.ask() == .waiting(["amber", "otter"]))
            #expect(!joining.isIn && joining.waitingWords == ["amber", "otter"])
            #expect(settings.configuration?.key == "shared-read")

            #expect(await joining.ask() == .letIn)
            #expect(joining.isIn && joining.waitingWords == nil)
            #expect(settings.accountTag == Self.otherTag)
            #expect(settings.fields(for: .production).readKey == "shared-read")
        }

        @Test("Being signed in to one server is not being signed in to the other")
        func joinsOnlyThatServer() async {
            let phone = Phone()
            let settings = phone.launch()
            let signIn = signIn(settings, Server([.tag(Self.tag)]), on: phone)
            #expect(await signIn.signIn(to: .production) == .signedIn)
            #expect(FirstRunJoining(world: .production, settings: settings, signIn: signIn).isIn)
            #expect(!FirstRunJoining(world: .dev, settings: settings, signIn: signIn).isIn)
        }

        @Test("Whoever the server will not let in is turned away from the first run, and not told to try again", arguments: [
            ("not_open_yet", SignInProblem.notOpenYet), ("sign_in_unavailable", .switchedOff), ("waiting_list_full", .waitingListFull),
        ])
        func turnedAway(code: String, problem: SignInProblem) async {
            let phone = Phone()
            let settings = phone.launch()
            let joining = FirstRunJoining(world: .production, settings: settings,
                                          signIn: signIn(settings, Server([.refusal(code), .refusal("service_unavailable")]), on: phone))
            #expect(await joining.ask() == .turnedAway(problem.message))
            #expect(await joining.ask() == .failed(SignInProblem.unexpected.message))
            #expect(!joining.isIn)
        }

        /// Whether an ordinary launch would open on the welcome.
        private func opensOnWelcome(_ phone: Phone) -> Bool {
            PhoneFirstRunHost.opensOnLaunch(on: phone.launch(), defaults: phone.defaults, arguments: ["Ironroad"])
        }

        @Test("A new install opens on the welcome")
        func welcomesNewInstall() {
            #expect(opensOnWelcome(Phone()))
        }

        @Test("A device connected with a setup code never opens on the welcome, nor once it has left")
        func neverWelcomesConnected() {
            let phone = Phone()
            let settings = phone.launch()
            save(shared, in: settings)
            #expect(!opensOnWelcome(phone))
            phone.keychain.profile = nil
            #expect(!opensOnWelcome(phone))
        }

        @Test("A device signed in with Apple never opens on the welcome, nor after signing out")
        func neverWelcomesSignedIn() async {
            let phone = Phone()
            let settings = phone.launch()
            let signIn = signIn(settings, Server([.tag(Self.tag)]), on: phone)
            #expect(await signIn.signIn(to: .production) == .signedIn)
            #expect(!opensOnWelcome(phone))
            #expect(await signIn.signOut())
            #expect(!opensOnWelcome(phone))
        }

        @Test("A connected device whose Keychain is still locked does not open on the welcome, at its first launch or later")
        func neverWelcomesLocked() {
            let phone = Phone()
            save(shared, in: phone.launch())
            phone.keychain.isLocked = true
            #expect(phone.launch().configuration == nil)
            #expect(!opensOnWelcome(phone))
            #expect(phone.defaults.integer(forKey: FirstRunLaunchPolicy.completedKey) == 0)
            phone.keychain.isLocked = false
            #expect(!opensOnWelcome(phone))
            #expect(phone.defaults.integer(forKey: FirstRunLaunchPolicy.completedKey) == FirstRunLaunchPolicy.currentVersion)
        }

        @Test("A connected device whose saved connection is missing or damaged does not open on the welcome",
              arguments: [nil, Data("{}".utf8)] as [Data?])
        func neverWelcomesDamaged(profile: Data?) {
            let phone = Phone()
            save(shared, in: phone.launch())
            phone.keychain.profile = profile
            #expect(phone.launch().isUnconnected)
            #expect(!opensOnWelcome(phone))
        }

        @Test("Closing Apple's sheet leaves the first run where it was")
        func joiningCancelled() async {
            let phone = Phone()
            let settings = phone.launch()
            let signIn = signIn(settings, Server([]), on: phone) { _ in throw CancellationError() }
            let joining = FirstRunJoining(world: .dev, settings: settings, signIn: signIn)
            #expect(await joining.ask() == .cancelled)
            #expect(!joining.isIn)
        }
    #endif

    @Test("Closing Apple's sheet says nothing, and any other trouble there says something")
    func appleSheet() async {
        let phone = Phone()
        let settings = phone.launch()
        let closed = signIn(settings, Server([]), on: phone) { _ in throw CancellationError() }
        #expect(await closed.signIn(to: .production) == .cancelled)
        let failed = signIn(settings, Server([]), on: phone) { _ in throw URLError(.unknown) }
        #expect(await failed.signIn(to: .production) == .failed(SignInProblem.appleFailed.message))
        #expect(closed.problem == nil && failed.problem == SignInProblem.appleFailed.message)
        #expect(settings.configuration == nil)
    }

    @Test("Signing in forgets every shared key for that server, those inside the build too")
    func forgetsSharedKeys() async throws {
        let phone = Phone()
        let settings = phone.launch(bundled: shared)
        #expect(settings.connectToDefaultWorldIfUnconfigured())
        // An older build remembered them under the world's old names.
        let names = ServerWorld.production.legacyStorageIDs + [ServerWorld.production.id]
        #expect(names.count > 1)
        phone.keychain.items["ironroad.serverWorlds.v1"] = try JSONEncoder()
            .encode(Dictionary(uniqueKeysWithValues: names.map { ($0, shared) }))
        #expect(settings.rememberedWorlds().count == names.count)
        let signIn = signIn(settings, Server([.tag(Self.tag)]), on: phone)
        // The shared keys are the owner's, whose tag this is not.
        #expect(await signIn.signIn(to: .production) == .replacesSomebody)
        #expect(settings.configuration?.key == "shared-read")
        #expect(signIn.replace() == .signedIn)

        #expect(Array(settings.rememberedWorlds().keys) == [ServerWorld.production.id])
        #expect(settings.fields(for: .production).readKey == "irk1_read1")
        #expect(settings.availableBundledWorlds.isEmpty)
    }

    @Test("Signing in to the test server, and out of it, keeps the way back to the real one", arguments: [true, false])
    func anotherServer(remembered: Bool) async throws {
        let phone = Phone()
        let settings = phone.launch()
        save(shared, in: settings)
        // As a connection that was made before servers were remembered.
        if !remembered { phone.keychain.items["ironroad.serverWorlds.v1"] = nil }
        let signIn = signIn(settings, Server([.tag(Self.tag)]), on: phone)
        #expect(await signIn.signIn(to: .dev) == .replacesSomebody)
        #expect(signIn.replace() == .signedIn)
        #expect(settings.configuration?.url.absoluteString == ServerWorld.dev.defaultURLString)
        #expect(settings.fields(for: .production) == shared)

        #expect(await signIn.signOut())
        #expect(phone.launch().fields(for: .production) == shared)
        #expect(settings.fields(for: .dev).readKey.isEmpty)
    }

    @Test("The owner's own sign-in replaces the shared keys without asking")
    func ownerIsKnown() async {
        let phone = Phone()
        let settings = phone.launch()
        save(shared, in: settings)
        let scope = settings.accountScope
        let owner = SHA256.hexDigest(Array("shared-read".utf8))
        #expect(await signIn(settings, Server([.tag(owner)]), on: phone).signIn(to: .production) == .signedIn)
        #expect(settings.accountScope == scope)
        #expect(settings.isSignedIn)
    }

    @Test("Somebody else's sign-in waits to be confirmed, and handing it back changes nothing")
    func somebodyElse() async {
        let phone = Phone()
        let server = Server([.tag(Self.tag), .tag(Self.otherTag), .tag(Self.otherTag)])
        let settings = phone.launch()
        let signIn = signIn(settings, server, on: phone)
        #expect(await signIn.signIn(to: .production) == .signedIn)

        #expect(await signIn.signIn(to: .production) == .replacesSomebody)
        await signIn.keepCurrentConnection()
        #expect(!signIn.isWaitingToReplace)
        #expect(settings.accountTag == Self.tag)
        #expect(await server.signedOut == ["irk1_app2"])

        #expect(await signIn.signIn(to: .production) == .replacesSomebody)
        #expect(signIn.replace() == .signedIn)
        #expect(settings.accountTag == Self.otherTag)
        // The first player's keys are not left open on the server.
        await signIn.keepUp()
        #expect(await server.signedOut == ["irk1_app2", "irk1_app1"])
        #expect(settings.owedSignOuts.isEmpty)
    }

    @Test("A confirmation is no good once the connection has changed under it")
    func staleConfirmation() async {
        let phone = Phone()
        let settings = phone.launch()
        save(shared, in: settings)
        let signIn = signIn(settings, Server([.tag(Self.tag)]), on: phone)
        #expect(await signIn.signIn(to: .production) == .replacesSomebody)
        var other = shared
        other.readKey = "another-read"
        save(other, in: settings)
        #expect(signIn.replace() == .failed(SignInProblem.tookTooLong.message))
        #expect(settings.configuration?.key == "another-read")
    }

    @Test("Signing out leaves the phone, and its Watch, connected to nothing for good")
    func signOut() async throws {
        let phone = Phone()
        let server = Server([.tag(Self.tag)])
        let settings = phone.launch(bundled: shared)
        let signIn = signIn(settings, server, on: phone)
        #expect(await signIn.signIn(to: .production) == .signedIn)
        let before = try #require(WatchConnectionTransfer.parse(settings.savedWatchApplicationContext ?? [:]))
        let version = settings.configurationVersion

        #expect(await signIn.signOut())
        #expect(await server.signedOut == ["irk1_app1"])
        #expect(settings.owedSignOuts.isEmpty)
        #expect(settings.isSignedOut && !settings.isSignedIn)
        #expect(settings.configurationVersion > version)
        #expect(settings.appleUserID == nil && settings.accountTag == nil)
        #expect(settings.fields(for: .production).readKey.isEmpty)
        #expect(settings.lastSignedInTag(.production) == Self.tag)

        let after = try #require(WatchConnectionTransfer.parse(settings.savedWatchApplicationContext ?? [:]))
        #expect(after.configuration.isEmpty)
        #expect(after.configuration.connectivityGeneration > before.configuration.connectivityGeneration)

        let relaunched = phone.launch(bundled: shared)
        #expect(relaunched.isSignedOut)
        #expect(relaunched.persistenceErrorMessage == nil)
        #expect(!relaunched.connectToDefaultWorldIfUnconfigured())
        #expect(relaunched.configuration == nil)
    }

    @Test("The Watch takes the empty connection and lets go of the player")
    func watchLetsGo() async throws {
        let phone = Phone()
        let settings = phone.launch()
        let signIn = signIn(settings, Server([.tag(Self.tag)]), on: phone)
        let watch = WatchConnectionOwnershipModel(profile: .init(serverURL: "", readKey: "", notificationWriteKey: "",
            connectivityGeneration: 0), snapshot: .initial(), hasPersistedProfile: false, persist: { _ in errSecSuccess })
        #expect(await signIn.signIn(to: .production) == .signedIn)
        #expect(watch.receive(try #require(WatchConnectionTransfer.parse(settings.savedWatchApplicationContext ?? [:]))))
        #expect(watch.profile.accountTag == Self.tag)
        #expect(await signIn.signOut())
        #expect(watch.receive(try #require(WatchConnectionTransfer.parse(settings.savedWatchApplicationContext ?? [:]))))
        #expect(watch.profile.readKey.isEmpty && watch.profile.accountTag == nil)
        #expect(!watch.canUsePhoneConnection)
    }

    @Test("A sign-out with no signal is owed, and paid at a later launch even with somebody else signed in")
    func owedSignOut() async {
        let phone = Phone()
        let server = Server([.tag(Self.tag), .tag(Self.otherTag)])
        let settings = phone.launch()
        let first = signIn(settings, server, on: phone)
        #expect(await first.signIn(to: .production) == .signedIn)
        await server.reach(false)
        #expect(await first.signOut())
        #expect(settings.isSignedOut)
        #expect(settings.owedSignOuts.map(\.appWriteKey) == ["irk1_app1"])
        await first.keepUp()
        #expect(settings.owedSignOuts.count == 1)

        await server.reach(true)
        let relaunched = phone.launch()
        let second = signIn(relaunched, server, on: phone)
        // Nobody is on this phone, so there is nothing to confirm.
        #expect(await second.signIn(to: .production) == .signedIn)
        await second.keepUp()
        #expect(await server.signedOut == ["irk1_app1"])
        #expect(relaunched.owedSignOuts.isEmpty)
        #expect(relaunched.accountTag == Self.otherTag)
    }

    @Test("A sign-out that cannot be saved leaves the player signed in, and tells the server nothing")
    func unsavedSignOut() async {
        let phone = Phone()
        let server = Server([.tag(Self.tag)])
        let settings = phone.launch()
        let signIn = signIn(settings, server, on: phone)
        #expect(await signIn.signIn(to: .production) == .signedIn)
        phone.keychain.refuses = true
        #expect(await signIn.signOut() == false)
        #expect(signIn.problem != nil)
        #expect(settings.isSignedIn && settings.configuration != nil)
        #expect(settings.owedSignOuts.isEmpty)
        #expect(await server.signedOut.isEmpty)
    }

    @Test("Removing Ironroad from an Apple Account signs the phone out, and anything else does not")
    func leftApple() async {
        let phone = Phone()
        let server = Server([.tag(Self.tag)])
        let settings = phone.launch()
        #expect(await signIn(settings, server, on: phone).signIn(to: .production) == .signedIn)
        await signIn(settings, server, on: phone).keepUp()
        #expect(settings.isSignedIn)
        await signIn(settings, server, on: phone, hasLeftApple: true).keepUp()
        #expect(settings.isSignedOut)
        #expect(await server.signedOut == ["irk1_app1"])
    }

    @Test("A refused key stops everything and deletes nothing, until the same player signs in again")
    func refusedKey() async throws {
        let phone = Phone()
        let settings = phone.launch()
        let signIn = signIn(settings, Server([.tag(Self.tag), .tag(Self.tag)]), on: phone)
        #expect(await signIn.signIn(to: .production) == .signedIn)
        let scope = settings.accountScope
        let version = settings.configurationVersion

        NotificationCenter.default.post(name: .serverRefusedKey, object: "irk1_somebody-elses")
        await onMainQueue()
        #expect(!settings.signInHasEnded)
        NotificationCenter.default.post(name: .serverRefusedKey, object: "irk1_notice1")
        await onMainQueue()
        #expect(settings.signInHasEnded)
        #expect(settings.configurationVersion == version + 1)
        #expect(settings.configuration == nil && settings.writeConfiguration == nil
            && settings.notificationWriteConfiguration == nil)
        #expect(settings.isSignedIn && settings.accountScope == scope)
        // If the server was at fault, the next launch carries on.
        #expect(phone.launch().configuration?.key == "irk1_read1")

        #expect(await signIn.signIn(to: .production) == .signedIn)
        #expect(!settings.signInHasEnded)
        #expect(settings.configuration?.key == "irk1_read2")
        #expect(settings.accountScope == scope)
    }

    // MARK: - Deleting the account

    /// Somebody who plays here, with a workout on the phone that is not sent.
    private func player(on phone: Phone, _ server: Server, canBeDeleted: Bool? = true) async throws
        -> (settings: ConnectionSettings, signIn: PhoneSignIn, scope: String) {
        let settings = phone.launch(), signIn = signIn(settings, server, on: phone, canBeDeleted: canBeDeleted)
        #expect(await signIn.signIn(to: .production) == .signedIn)
        phone.defaults.set(FirstRunLaunchPolicy.currentVersion, forKey: FirstRunLaunchPolicy.completedKey)
        try phone.write(phone.draft(settings.accountScope))
        return (settings, signIn, settings.accountScope)
    }

    @Test("A deleted account leaves nothing on the phone and no way back in, and the Watch is told whose it was")
    func deletesAccount() async throws {
        let phone = Phone(), server = Server([.tag(Self.tag), .tag(Self.otherTag)])
        let (settings, signIn, scope) = try await player(on: phone, server)
        #expect(!signIn.canDelete)
        await signIn.findOutWhetherDeletable()
        #expect(signIn.canDelete)
        signIn.asksToDelete = true
        await signIn.deleteAccount()

        #expect(await server.askedToDelete == ["irk1_app1"])
        #expect(signIn.farewell == [ConnectionCopy.deleted] && signIn.problem == nil && !signIn.asksToDelete && !signIn.canDelete)
        #expect(!settings.isSignedIn && settings.configuration == nil && settings.appleUserID == nil)
        // The server has ended the keys itself.
        #expect(settings.owedSignOuts.isEmpty)
        #expect(await server.signedOut.isEmpty)
        #expect(!phone.has(phone.draft(scope)))
        #expect(settings.newPlayerNeedsInstallation)
        #expect(phone.defaults.integer(forKey: FirstRunLaunchPolicy.completedKey) == FirstRunLaunchPolicy.owedToNewPlayer)
        #if os(iOS)
            let toWatch = try #require(settings.savedWatchApplicationContext.flatMap(WatchConnectionTransfer.parse))
            #expect(toWatch.deletedPlayer == scope && !toWatch.configuration.isUsable)
        #endif

        let relaunched = phone.launch(bundled: shared)
        #expect(relaunched.configuration == nil && relaunched.availableBundledWorlds.isEmpty)
        // Nobody is left to ask about, so the next person simply signs in.
        #expect(await self.signIn(relaunched, server, on: phone).signIn(to: .production) == .signedIn)
        #expect(relaunched.accountTag == Self.otherTag)
        signIn.putAway()
        #expect(signIn.farewell.isEmpty)
    }

    #if os(iOS)
        /// Which players' keys for the iPad's heart rate have been taken out of the Keychain, and so out of iCloud.
        @MainActor private final class SharedKeys {
            private(set) var deleted: [String] = []
            var nearby: NearbyKeys { NearbyKeys(read: { _ in nil }, make: { _ in nil }, delete: { [self] in deleted.append($0) }) }
        }

        @Test("A deleted account takes the trial record and the key its iPhone and iPad share, and only once it is surely deleted", arguments: [true, false])
        func deletionTakesRecordAndKey(isAnswered: Bool) async throws {
            let phone = Phone(), name = UUID().uuidString, server = Server([.tag(Self.tag)], name: name), keys = SharedKeys()
            let (settings, signIn, scope) = try await player(on: phone, server)
            settings.nearbyKeys = keys.nearby
            try phone.write(phone.trialRecord)
            if !isAnswered { await server.answerDeletion(nil) }
            await signIn.deleteAccount()
            if !isAnswered {
                #expect(keys.deleted.isEmpty && phone.has(phone.trialRecord))
                NotificationCenter.default.post(name: .serverRefusedKey, object: "irk1_read\(name)1")
                await onMainQueue()
            }
            #expect(!settings.isSignedIn && keys.deleted == [scope] && !phone.has(phone.trialRecord))
        }

        /// The owner is offered no deletion, and the server refuses one: nothing here may touch what is theirs.
        @Test("Nothing but a deletion takes the trial record or the shared key: not a refused one, a refused key, signing out or making way")
        func onlyDeletionTakesRecordAndKey() async throws {
            let phone = Phone(), name = UUID().uuidString, keys = SharedKeys()
            let server = Server([.tag(Self.tag), .tag(Self.tag), .tag(Self.otherTag), .tag(Self.tag)], name: name)
            let (settings, signIn, scope) = try await player(on: phone, server)
            settings.nearbyKeys = keys.nearby
            try phone.write(phone.trialRecord)

            await server.answerDeletion(403, "owner_stays")
            await signIn.deleteAccount()
            #expect(signIn.problem == SignInProblem.ownerStays.message)
            NotificationCenter.default.post(name: .serverRefusedKey, object: "irk1_app\(name)1")
            await onMainQueue()
            #expect(settings.signInHasEnded)
            #expect(await signIn.signIn(to: .production) == .signedIn)
            #expect(await signIn.signOut())

            #expect(await signIn.signIn(to: .production) == .replacesSomebody)
            #expect(signIn.replace() == .signedIn)
            #expect(!phone.has(phone.draft(scope)), "they made way")
            #expect(await signIn.signIn(to: .production) == .replacesSomebody)
            #expect(signIn.replace() == .signedIn)
            #expect(settings.accountScope == scope)
            #expect(keys.deleted.isEmpty && phone.has(phone.trialRecord))
        }
    #endif

    @Test("The button is there only when the server says so", arguments: [false, nil])
    func notDeletable(answer: Bool?) async throws {
        let phone = Phone()
        let (_, signIn, _) = try await player(on: phone, Server([.tag(Self.tag)]), canBeDeleted: answer)
        await signIn.findOutWhetherDeletable()
        #expect(!signIn.canDelete)
    }

    @Test("A refusal deletes nothing, and neither does a sign-in that ends later", arguments: [
        (403, "sign_in_refused", SignInProblem.notTheirAccount), (403, "owner_stays", .ownerStays),
        (409, "ticket_expired", .tookTooLong), (503, "apple_unreachable", .appleUnreachable),
    ])
    func deletionRefused(status: Int, code: String, problem: SignInProblem) async throws {
        let phone = Phone(), server = Server([.tag(Self.tag)])
        let (settings, signIn, scope) = try await player(on: phone, server)
        await server.answerDeletion(status, code)
        await signIn.deleteAccount()
        #expect(signIn.problem == problem.message && signIn.farewell.isEmpty)
        #expect(settings.configuration != nil)
        NotificationCenter.default.post(name: .serverRefusedKey, object: "irk1_app1")
        await onMainQueue()
        #expect(settings.signInHasEnded && settings.accountScope == scope && phone.has(phone.draft(scope)))
    }

    @Test("When the answer is lost, the next refusal of the key says that the account is gone", arguments: [true, false])
    func deletionAnswerLost(asksAgain: Bool) async throws {
        let phone = Phone(), server = Server([.tag(Self.tag)])
        let (settings, signIn, scope) = try await player(on: phone, server)
        await server.answerDeletion(nil)
        await signIn.deleteAccount()
        #expect(signIn.problem == SignInProblem.offline.message)
        #expect(settings.configuration != nil && phone.has(phone.draft(scope)))
        if asksAgain {
            await server.answerDeletion(401, "unauthorized")
            await signIn.deleteAccount()
            #expect(signIn.farewell == [ConnectionCopy.deleted, ConnectionCopy.deletedAtApple])
        } else {
            NotificationCenter.default.post(name: .serverRefusedKey, object: "irk1_read1")
            await onMainQueue()
        }
        #expect(!settings.isSignedIn && !settings.signInHasEnded && !phone.has(phone.draft(scope)))
    }

    @Test("If the account turns out to be there after a lost answer, a later refusal deletes nothing")
    func deletionNeverArrived() async throws {
        let phone = Phone(), server = Server([.tag(Self.tag)])
        let (settings, signIn, scope) = try await player(on: phone, server)
        await server.answerDeletion(nil)
        await signIn.deleteAccount()
        #expect(settings.deletionIsUnanswered)
        await signIn.keepUp()
        #expect(!settings.deletionIsUnanswered)
        NotificationCenter.default.post(name: .serverRefusedKey, object: "irk1_read1")
        await onMainQueue()
        #expect(settings.signInHasEnded && phone.has(phone.draft(scope)))
    }

    @Test("Closing Apple's sheet deletes nothing and says nothing")
    func deletionCancelled() async throws {
        let phone = Phone(), server = Server([.tag(Self.tag)])
        let (settings, _, scope) = try await player(on: phone, server)
        let closed = signIn(settings, server, on: phone) { _ in throw CancellationError() }
        await closed.deleteAccount()
        #expect(closed.problem == nil && settings.isSignedIn && phone.has(phone.draft(scope)))
        #expect(await server.askedToDelete.isEmpty)
    }

    @Test("A phone that cannot save being cleared says so, and is cleared when it is asked again")
    func deletionCannotBeSaved() async throws {
        let phone = Phone(), server = Server([.tag(Self.tag)])
        let (settings, signIn, scope) = try await player(on: phone, server)
        phone.keychain.refuses = true
        await signIn.deleteAccount()
        #expect(signIn.problem != nil && signIn.farewell.isEmpty)
        #expect(settings.isSignedIn && phone.has(phone.draft(scope)) && !settings.newPlayerNeedsInstallation)
        #expect(phone.defaults.integer(forKey: FirstRunLaunchPolicy.completedKey) == FirstRunLaunchPolicy.currentVersion)
        phone.keychain.refuses = false
        await server.answerDeletion(401, "unauthorized")
        await signIn.deleteAccount()
        #expect(!settings.isSignedIn && !phone.has(phone.draft(scope)))
    }

    // MARK: - A different person on the same device

    @Test("Somebody else starts clean: the last player's files and settings go, and the device takes a new name")
    func startsClean() async throws {
        let phone = Phone()
        let settings = phone.launch()
        let signIn = signIn(settings, Server([.tag(Self.tag), .tag(Self.otherTag)]), on: phone)
        #expect(await signIn.signIn(to: .production) == .signedIn)
        #expect(!settings.newPlayerNeedsInstallation)
        let first = settings.accountScope
        try phone.write(phone.copy(first))
        phone.defaults.set("fox", forKey: "ironroad.activePet." + first)
        phone.defaults.set(FirstRunLaunchPolicy.currentVersion, forKey: FirstRunLaunchPolicy.completedKey)

        #expect(await signIn.signIn(to: .production) == .replacesSomebody)
        #expect(signIn.question?.lines == [ConnectionCopy.signInReplaceHint(on: DeviceWords.kind)])
        #expect(phone.has(phone.copy(first)), "nothing goes before the player has said so")
        #expect(signIn.replace() == .signedIn)

        #expect(!phone.has(phone.copy(first)))
        #expect(phone.defaults.object(forKey: "ironroad.activePet." + first) == nil)
        #expect(settings.newPlayerNeedsInstallation)
        #expect(phone.defaults.integer(forKey: FirstRunLaunchPolicy.completedKey) == FirstRunLaunchPolicy.owedToNewPlayer)

        // A page that was still saving put one back.
        try phone.write(phone.copy(first))
        try phone.write(phone.copy(settings.accountScope))
        let relaunched = phone.launch()
        #expect(!phone.has(phone.copy(first)))
        #expect(phone.has(phone.copy(relaunched.accountScope)))
        // Once: what is under that name from now on is there for a reason.
        try phone.write(phone.copy(first))
        _ = phone.launch()
        #expect(phone.has(phone.copy(first)))
    }

    @Test("The same player keeps everything, through new keys and after signing out", arguments: [true, false])
    func samePlayerKeepsAll(signsOut: Bool) async throws {
        let phone = Phone()
        let settings = phone.launch()
        let signIn = signIn(settings, Server([.tag(Self.tag), .tag(Self.tag)]), on: phone)
        #expect(await signIn.signIn(to: .production) == .signedIn)
        let scope = settings.accountScope
        try phone.write(phone.draft(scope))
        if signsOut { #expect(await signIn.signOut()) }
        #expect(await signIn.signIn(to: .production) == .signedIn)
        _ = phone.launch()
        #expect(settings.accountScope == scope && phone.has(phone.draft(scope)))
        #expect(!settings.newPlayerNeedsInstallation)
    }

    @Test("The owner, connected with the shared keys, keeps everything when they sign in as themselves")
    func ownerKeepsAll() async throws {
        let phone = Phone()
        let settings = phone.launch()
        save(shared, in: settings)
        let scope = settings.accountScope
        try phone.write(phone.draft(scope))
        let owner = SHA256.hexDigest(Array("shared-read".utf8))
        #expect(await signIn(settings, Server([.tag(owner)]), on: phone).signIn(to: .production) == .signedIn)
        _ = phone.launch()
        #expect(phone.has(phone.draft(scope)))
        #expect(!settings.newPlayerNeedsInstallation)
    }

    @Test("Another server, or a setup code, takes nobody's place")
    func onlyASignInOnThatServer() async throws {
        let phone = Phone()
        let settings = phone.launch()
        save(shared, in: settings)
        let owner = settings.accountScope
        try phone.write(phone.draft(owner))
        let signIn = signIn(settings, Server([.tag(Self.tag)]), on: phone)
        #expect(await signIn.signIn(to: .dev) == .replacesSomebody)
        #expect(signIn.question?.lines == [ConnectionCopy.signInReplaceHint(on: DeviceWords.kind)])
        #expect(signIn.replace() == .signedIn)
        let tester = settings.accountScope
        try phone.write(phone.draft(tester))
        save(shared, in: settings)
        _ = phone.launch()
        #expect(phone.has(phone.draft(owner)) && phone.has(phone.draft(tester)))
    }

    @Test("Something unsent is said first, even on a phone nobody is signed in to, and stays if the answer is no")
    func asksOverUnsent() async throws {
        let phone = Phone()
        let server = Server([.tag(Self.tag), .tag(Self.otherTag), .tag(Self.otherTag)])
        let settings = phone.launch()
        let signIn = signIn(settings, server, on: phone)
        #expect(await signIn.signIn(to: .production) == .signedIn)
        let first = settings.accountScope
        try phone.write(phone.draft(first))
        #expect(await signIn.signOut())

        #expect(await signIn.signIn(to: .production) == .replacesSomebody)
        #expect(signIn.question?.title == ConnectionCopy.startCleanTitle)
        #expect(signIn.question?.lines == [ConnectionCopy.signInUnsentHint(on: DeviceWords.kind)])
        await signIn.keepCurrentConnection()
        #expect(settings.isSignedOut && phone.has(phone.draft(first)))

        #expect(await signIn.signIn(to: .production) == .replacesSomebody)
        #expect(signIn.replace() == .signedIn)
        #expect(!phone.has(phone.draft(first)))
    }

    @Test("A sign-in that cannot be saved clears nothing, now or later")
    func unsavedSignInClearsNothing() async throws {
        let phone = Phone()
        let settings = phone.launch()
        let signIn = signIn(settings, Server([.tag(Self.tag), .tag(Self.otherTag)]), on: phone)
        #expect(await signIn.signIn(to: .production) == .signedIn)
        let first = settings.accountScope
        try phone.write(phone.draft(first))
        phone.defaults.set(FirstRunLaunchPolicy.currentVersion, forKey: FirstRunLaunchPolicy.completedKey)
        #expect(await signIn.signIn(to: .production) == .replacesSomebody)
        phone.keychain.refuses = true
        guard case .failed = signIn.replace() else { Issue.record("it was saved"); return }
        #expect(settings.accountScope == first && !settings.newPlayerNeedsInstallation)
        #expect(phone.defaults.integer(forKey: FirstRunLaunchPolicy.completedKey) == FirstRunLaunchPolicy.currentVersion)
        _ = phone.launch()
        #expect(phone.has(phone.draft(first)))
    }

    #if os(iOS)
        @Test("Somebody new on a phone that was played on before is welcomed, and only once")
        func welcomesTheNext() async {
            let phone = Phone()
            let settings = phone.launch()
            let signIn = signIn(settings, Server([.tag(Self.tag), .tag(Self.otherTag)]), on: phone)
            #expect(await signIn.signIn(to: .production) == .signedIn)
            #expect(!opensOnWelcome(phone))
            #expect(await signIn.signOut())
            #expect(await signIn.signIn(to: .production) == .signedIn)
            #expect(opensOnWelcome(phone))
            PhoneFirstRunHost.markCompleted(phone.defaults)
            #expect(!opensOnWelcome(phone))
        }

        @Test("The welcome never signs in over something unsent: it says where to go on")
        func welcomeLeavesUnsent() async throws {
            let phone = Phone()
            let server = Server([.tag(Self.tag), .tag(Self.otherTag)])
            let settings = phone.launch()
            let signIn = signIn(settings, server, on: phone)
            #expect(await signIn.signIn(to: .dev) == .signedIn)
            let first = settings.accountScope
            try phone.write(phone.draft(first))
            let joining = FirstRunJoining(world: .dev, settings: settings, signIn: signIn)
            #expect(await joining.ask() == .failed(ConnectionCopy.signInUnsentElsewhere(on: DeviceWords.kind)))
            #expect(settings.accountScope == first && phone.has(phone.draft(first)))
            // The keys it was given and will not use are handed back.
            #expect(await server.signedOut == ["irk1_app2"])
        }
    #endif

    /// Lets a notification delivered on the main queue arrive.
    private func onMainQueue() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }
}
