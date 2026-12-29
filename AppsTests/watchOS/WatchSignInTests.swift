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
        #expect(connect(3, readKey: "irk1_friend", tag: Self.tag))
        #expect(settings.newPlayerNeedsInstallation)
        #expect(!has(files(owner).copy) && has(files(owner).workout))

        // The shared keys name nobody new, so they clear nothing.
        let friend = settings.accountScope
        try write(files(friend).copy)
        #expect(connect(4, readKey: "shared-read", tag: nil))
        #expect(has(files(friend).copy))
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

        func hear(_ deleted: String) {
            settings.applyTransferredContext(.init(configuration: .init(serverURL: "", readKey: "", notificationWriteKey: "",
                connectivityGeneration: 2), snapshot: .initial(), deletedPlayer: deleted))
        }
        hear("somebody-else")
        #expect(FileManager.default.fileExists(atPath: workout.path))
        hear(player)
        #expect(!FileManager.default.fileExists(atPath: workout.path))
        #expect(settings.configuration == nil && settings.watchSignInHolder.current == nil)
    }
}
