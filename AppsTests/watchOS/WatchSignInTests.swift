import Foundation
import IronroadCore
import Security
import Testing

@testable import Ironroad

@MainActor
@Suite("Signing in on the Watch itself")
struct WatchSignInTests {
    private static let tag = String(repeating: "a1", count: 32)

    private actor Server {
        var answers: [(Int, String)]
        private(set) var sent: [(path: String, body: String, key: String?)] = []
        var isReachable = true
        init(_ answers: [(Int, String)]) { self.answers = answers }
        func cutOff() { isReachable = false }
        func post(_ path: String, _ body: Data, _ key: String?) throws -> (status: Int, body: Data) {
            guard isReachable else { throw URLError(.notConnectedToInternet) }
            sent.append((path, String(decoding: body, as: UTF8.self), key))
            switch path {
            case "/auth/apple/challenge": return (200, Data(#"{"schemaVersion":1,"nonce":"n","ticket":"t"}"#.utf8))
            case "/auth/sign-out": return (204, Data())
            default:
                let (status, text) = answers.removeFirst()
                return (status, Data(text.utf8))
            }
        }
    }

    private static let letIn = (200, """
        {"schemaVersion":1,"status":"signedIn","accountTag":"\(tag)","readKey":"irk1_read",
         "notificationWriteKey":"irk1_notice","watchKey":"irw1_changes"}
        """)

    private func watch(_ server: Server, hasLeftApple: Bool = false) -> (settings: ConnectionSettings, signIn: WatchSignIn) {
        let settings = ConnectionSettings(defaults: UserDefaults(suiteName: UUID().uuidString)!, activatesConnectivity: false,
                                          loadsStoredValues: false, watchProfileWriter: { _ in errSecSuccess })
        return (settings, WatchSignIn(settings: settings, services: .init(
            askApple: { _ in AppleNote(identityToken: "note", user: "apple-user") }, hasLeftApple: { _ in hasLeftApple },
            post: { _ in { path, body, key in try await server.post(path, body, key) } })))
    }

    @Test("It waits with its words, then plays with a key of its own to make changes, with no iPhone")
    func signsIn() async throws {
        let server = Server([(202, #"{"schemaVersion":1,"status":"waiting","words":["amber","otter"]}"#), Self.letIn])
        let (settings, signIn) = watch(server)
        await signIn.signIn()
        #expect(signIn.waitingWords == ["amber", "otter"])
        #expect(settings.configuration == nil)
        await signIn.signIn()
        #expect(signIn.problem == nil && signIn.waitingWords == nil && signIn.isSignedIn)
        #expect(settings.configuration?.key == "irk1_read")
        #expect(settings.configuration?.url.absoluteString == ServerWorld.production.defaultURLString)
        #expect(settings.notificationWriteConfiguration?.key == "irk1_notice")
        #expect(settings.watchWriteConfiguration?.key == "irw1_changes")
        #expect(settings.watchGrant?.readsOutings == true)
        #expect(await server.sent.last?.body.contains(#""device":"watch""#) == true)
    }

    @Test("Signing out tells the server and leaves nothing; with no signal it stays signed in and says so")
    func signsOut() async throws {
        let server = Server([Self.letIn])
        let (settings, signIn) = watch(server)
        await signIn.signIn()
        await signIn.signOut()
        #expect(await server.sent.last?.key == "irw1_changes")
        #expect(settings.configuration == nil && settings.watchWriteConfiguration == nil && !signIn.isSignedIn)

        let cutOff = Server([Self.letIn])
        let second = watch(cutOff)
        await second.signIn.signIn()
        await cutOff.cutOff()
        await second.signIn.signOut()
        #expect(second.signIn.isSignedIn)
        #expect(second.signIn.problem == SignInProblem.offline.message)
    }

    @Test("When the server refuses its key for changes, the whole sign-in is over and Apple's button is back")
    func refused() async throws {
        // Every sign-in gives new keys.
        let server = Server([Self.letIn, (200, Self.letIn.1.replacing("irk1_read", with: "irk1_again"))])
        let (settings, signIn) = watch(server)
        await signIn.signIn()
        await settings.requestWatchGrant(.refused)
        #expect(settings.signInHasEnded && settings.configuration == nil && !signIn.isSignedIn)
        await signIn.signIn()
        #expect(settings.configuration?.key == "irk1_again" && signIn.isSignedIn)
    }

    @Test("Off on the iPhone is off, however the Watch is connected")
    func changesOff() async throws {
        let (settings, signIn) = watch(Server([Self.letIn]))
        await signIn.signIn()
        settings.takeWatchGrant(WatchGrant(scope: ReadRequestIdentity.current(settings).scope, revision: 9, watchKey: nil,
                                           changes: .off, readsOutings: false))
        #expect(settings.watchWriteConfiguration == nil && settings.watchGrant?.changes == .off)
        #expect(settings.configuration != nil)
    }

    @Test("Removing Ironroad from the Apple Account signs the Watch out")
    func leftApple() async throws {
        let server = Server([Self.letIn])
        let (settings, signIn) = watch(server, hasLeftApple: true)
        await signIn.signIn()
        await signIn.keepUp()
        #expect(settings.configuration == nil)
        #expect(await server.sent.last?.body.contains("apple") == true)
    }

    @Test("When the iPhone's player changes, the Watch lets go of the last one's things but keeps a workout it has not sent")
    func anotherPlayer() throws {
        let suite = UUID().uuidString, folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false,
                                          watchProfileWriter: { _ in errSecSuccess }, playersFolder: folder)
        func connect(_ generation: Int64, readKey: String, tag: String?) -> Bool {
            settings.applyTransferredContext(.init(configuration: .init(serverURL: ServerWorld.production.defaultURLString,
                readKey: readKey, notificationWriteKey: "irk1_notice", connectivityGeneration: generation, accountTag: tag), snapshot: .initial()))
        }
        func files(_ scope: String) -> (copy: URL, workout: URL) {
            let name = SHA256.hexDigest(Array(scope.utf8))
            return (folder.appendingPathComponent("ReadSnapshots/skills-\(name).json"), folder.appendingPathComponent("Train/\(name)/unsent-1.json"))
        }
        func write(_ url: URL) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: url)
        }
        func has(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

        // The owner's shared keys, then the owner's own sign-in: one player.
        #expect(connect(1, readKey: "shared-read", tag: nil))
        let owner = settings.accountScope
        try write(files(owner).copy)
        #expect(connect(2, readKey: "irk1_owner", tag: SHA256.hexDigest(Array("shared-read".utf8))))
        #expect(settings.accountScope == owner && has(files(owner).copy) && !settings.newPlayerNeedsInstallation)

        // Signed out, and then somebody else.
        try write(files(owner).workout)
        let record = folder.appendingPathComponent("Train/Ironroad trial record.txt")
        try write(record)
        let rub = try JSONEncoder().encode([owner: Data("a rub".utf8)])
        defaults.set(rub, forKey: PlayerTraces.waitingRubs)
        #expect(connect(3, readKey: "irk1_friend", tag: Self.tag))
        #expect(settings.newPlayerNeedsInstallation)
        #expect(!has(files(owner).copy) && has(files(owner).workout))
        #expect(defaults.data(forKey: PlayerTraces.waitingRubs) == rub, "a lamp rub with no answer waits for its own player as well")
        #expect(has(record), "nobody's account is deleted")

        // The shared keys name nobody new, so they clear nothing.
        let friend = settings.accountScope
        try write(files(friend).copy)
        #expect(connect(4, readKey: "shared-read", tag: nil))
        #expect(has(files(friend).copy))
    }

    /// A Watch signed in as the player of `tag`, and what its iPhone says, whoever plays there.
    @MainActor private final class Pair {
        let settings: ConnectionSettings
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let defaults: UserDefaults
        private let suite = UUID().uuidString
        /// A key that is refused is refused everywhere in the process, so no two pairs share one.
        private let id = UUID().uuidString
        static let friend = String(repeating: "b2", count: 32)
        static let switches = WatchMedalSwitches([.running: [.gold]])

        init() {
            defaults = UserDefaults(suiteName: suite)!
            settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false,
                                          watchProfileWriter: { _ in errSecSuccess }, playersFolder: folder)
            #expect(settings.watchSignInHolder.keep(.init(serverURL: ServerWorld.production.defaultURLString, accountTag: WatchSignInTests.tag, readKey: key("watch"),
                notificationWriteKey: key("watch-notice"), watchKey: "irw1_changes", appleUser: "apple-user")))
            #expect(settings.ownSignInChanged())
        }

        func key(_ word: String) -> String { "irk1_\(word)-\(id)" }
        var keyInUse: String? { settings.configuration?.key }

        func clear() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }

        func connection(_ word: String, tag: String) -> WatchCompanionConnectionConfiguration {
            .init(serverURL: ServerWorld.production.defaultURLString, readKey: key(word), notificationWriteKey: key(word + "-notice"),
                  connectivityGeneration: 1, accountTag: tag)
        }

        /// All that an iPhone sends about its player.
        func hear(_ word: String, tag: String, revision: Int64) {
            let energy = RecoveryEnergyDeviceSnapshot(storeInstanceID: word, revision: revision, balance: 65, band: RecoveryEnergyCalculator.band(for: 65),
                                                      entries: [], sleepState: .notEnabled, refreshedAt: Date(timeIntervalSince1970: 0))
            settings.applyTransferredContext(.init(configuration: connection(word, tag: tag), snapshot: energy, inventory: .init(revision: 90),
                                                   heart: WatchHeartReference(maximum: 190, resting: 50 + Double(revision)), medals: Self.switches))
        }

        var holdsNothingOfThePhones: Bool {
            settings.heartReference == nil && settings.medalSwitches == nil && settings.inventoryTransfer.revision == 0
                && !settings.recoveryEnergySnapshot.isFromAStore
        }

        func refuse(_ word: String) async {
            NotificationCenter.default.post(name: .serverRefusedKey, object: key(word))
            for _ in 0..<50 { await Task.yield() }
        }
    }

    @Test("Two players, one pair: beside a friend's iPhone the Watch stays its own player's, until they sign out here")
    func twoPlayersOnePair() throws {
        let pair = Pair(), settings = pair.settings
        defer { pair.clear() }
        let player = settings.accountScope, friend = pair.connection("friend", tag: Pair.friend).player
        let copy = pair.folder.appendingPathComponent("ReadSnapshots/skills-\(SHA256.hexDigest(Array(player.utf8))).json")
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: copy)

        pair.hear("friend", tag: Pair.friend, revision: 1)
        pair.hear("friend", tag: Pair.friend, revision: 2)
        settings.takeWatchGrant(WatchGrant(scope: friend, revision: 99, watchKey: "irw1_friend", changes: .on, readsOutings: false))
        #expect(pair.keyInUse == pair.key("watch") && settings.accountScope == player && pair.holdsNothingOfThePhones)
        #expect(settings.watchWriteConfiguration?.key == "irw1_changes")
        #expect(FileManager.default.fileExists(atPath: copy.path) && !settings.newPlayerNeedsInstallation)

        // A workout in hand there: with its mark, and from an older app that sends none.
        #expect(settings.phoneIsSomebodyElses && !settings.phoneIsThisPlayers())
        #expect(!settings.phoneIsThisPlayers(saying: BesideState.mark(of: friend)))
        #expect(settings.phoneIsThisPlayers(saying: BesideState.mark(of: player)), "the iPhone is theirs again, and its connection is still on the way")

        // With no sign-in of its own the Watch follows its iPhone, whoever plays there.
        #expect(settings.watchSignInHolder.keep(nil) && settings.ownSignInChanged())
        pair.hear("friend", tag: Pair.friend, revision: 3)
        #expect(pair.keyInUse == pair.key("friend") && settings.medalSwitches == Pair.switches && settings.heartReference?.resting == 53)
        #expect(settings.inventoryTransfer.revision == 90 && settings.recoveryEnergySnapshot.revision == 3)
        #expect(!settings.phoneIsSomebodyElses && settings.phoneIsThisPlayers(saying: BesideState.mark(of: player)))
    }

    @Test("An iPhone of the same player goes on telling the Watch about them after the server has ended its keys")
    func samePlayerWithEndedKeys() async throws {
        let pair = Pair(), settings = pair.settings
        defer { pair.clear() }
        pair.hear("phone", tag: Self.tag, revision: 1)
        #expect(pair.keyInUse == pair.key("phone") && !settings.phoneIsSomebodyElses)
        await pair.refuse("phone")
        #expect(pair.keyInUse == pair.key("watch"))
        pair.hear("phone", tag: Self.tag, revision: 2)
        #expect(pair.keyInUse == pair.key("watch") && settings.recoveryEnergySnapshot.revision == 2)
        #expect(settings.medalSwitches == Pair.switches && settings.heartReference?.resting == 52 && settings.inventoryTransfer.revision == 90)
        #expect(settings.phoneIsThisPlayers())
    }

    @Test("Once the server has ended the Watch's own sign-in it follows a friend's iPhone, and the two do not take it from each other")
    func endedSignInGivesWay() async throws {
        let pair = Pair(), settings = pair.settings
        defer { pair.clear() }
        pair.hear("friend", tag: Pair.friend, revision: 1)
        await pair.refuse("watch")
        #expect(pair.keyInUse == pair.key("friend") && settings.watchSignInHolder.current == nil)
        let version = settings.configurationVersion
        pair.hear("friend", tag: Pair.friend, revision: 2)
        #expect(pair.keyInUse == pair.key("friend") && settings.configurationVersion == version && settings.medalSwitches == Pair.switches)
    }

    @Test("When the iPhone says that a player was deleted, the Watch keeps nothing of theirs, its own sign-in included", arguments: [false, true])
    func deletedPlayer(isOwnSignIn: Bool) async throws {
        let suite = UUID().uuidString, folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false,
                                          watchProfileWriter: { _ in errSecSuccess }, playersFolder: folder)
        let address = ServerWorld.production.defaultURLString
        if isOwnSignIn {
            #expect(settings.watchSignInHolder.keep(.init(serverURL: address, accountTag: Self.tag, readKey: "irk1_read",
                notificationWriteKey: "irk1_notice", watchKey: "irw1_changes", appleUser: "apple-user")))
            #expect(settings.ownSignInChanged())
        } else {
            #expect(settings.applyTransferredContext(.init(configuration: .init(serverURL: address, readKey: "irk1_read",
                notificationWriteKey: "irk1_notice", connectivityGeneration: 1, accountTag: Self.tag), snapshot: .initial())))
        }
        let player = settings.accountScope
        let workout = folder.appendingPathComponent("Train/\(SHA256.hexDigest(Array(player.utf8)))/unsent-1.json")
        try FileManager.default.createDirectory(at: workout.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: workout)
        let record = folder.appendingPathComponent("Train/Ironroad trial record.txt")
        try Data("{}".utf8).write(to: record)
        let rubs = [player: Data("theirs".utf8), "somebody-else": Data("another's".utf8)]
        defaults.set(try JSONEncoder().encode(rubs), forKey: PlayerTraces.waitingRubs)
        func waiting() throws -> [String] {
            let saved = try #require(defaults.data(forKey: PlayerTraces.waitingRubs))
            return try JSONDecoder().decode([String: Data].self, from: saved).keys.sorted()
        }

        func hear(_ deleted: String) {
            settings.applyTransferredContext(.init(configuration: .init(serverURL: "", readKey: "", notificationWriteKey: "",
                connectivityGeneration: 2), snapshot: .initial(), deletedPlayer: deleted))
        }
        hear("somebody-else")
        #expect(FileManager.default.fileExists(atPath: workout.path))
        #expect(try waiting() == [player, "somebody-else"].sorted())
        #expect(FileManager.default.fileExists(atPath: record.path))
        hear(player)
        #expect(!FileManager.default.fileExists(atPath: workout.path) && !FileManager.default.fileExists(atPath: record.path))
        #expect(try waiting() == ["somebody-else"])
        #expect(settings.configuration == nil && settings.watchSignInHolder.current == nil)

        // A workout that was still being saved put its file back. There is nobody to keep it for.
        try FileManager.default.createDirectory(at: workout.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: workout)
        _ = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: true, bundledCredentials: { _ in nil },
                               watchProfileLoader: { _ in .missing }, watchProfileWriter: { _ in errSecSuccess }, playersFolder: folder)
        #expect(!FileManager.default.fileExists(atPath: workout.path))
    }
}
