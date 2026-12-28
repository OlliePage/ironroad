import Foundation
@testable import Ironroad
import IronroadCore
import Testing

/// A setup code that comes by a link, or by the camera held up to a picture of
/// one. Anybody can make a link, so opening one must leave a connected device
/// exactly as it was: its server, its keys, whose they are, and so its Watch,
/// which follows whatever the iPhone saves.
@Suite("Connecting by a link")
@MainActor
struct SetupLinkConnectionTests {
    private static let shared = ServerWorldCredentials(urlString: ServerWorld.production.defaultURLString,
        readKey: "fixture-read", appWriteKey: "fixture-write", notificationWriteKey: "fixture-notice")
    private static let signedIn = ServerWorldCredentials(urlString: ServerWorld.production.defaultURLString,
        readKey: "irk1_fixture", appWriteKey: "irk1_fixture-write", notificationWriteKey: "irk1_fixture-notice",
        accountTag: String(repeating: "a", count: 64), appleUserID: "apple-user-fixture")
    private static let another = ServerWorldCredentials(urlString: ServerWorld.dev.defaultURLString,
        readKey: "other-read", appWriteKey: "other-write", notificationWriteKey: "other-notice")

    /// Counts what is written to the Keychain, where the connection lives.
    private final class Written { var count = 0 }

    @MainActor private struct Device {
        let settings: ConnectionSettings
        let written: Written
        let place = SettingsPlace()

        /// All that a connection is, and how often it was ever written.
        var connection: [String] {
            [settings.serverURLString, settings.readKey, settings.appWriteKey, settings.notificationWriteKey,
             settings.accountTag ?? "", settings.appleUserID ?? "", settings.accountScope,
             "\(settings.isSignedIn)", "\(settings.configurationVersion)", "\(written.count)"]
        }

        /// What the app does with a link: Settings, opened afresh at Connection.
        func opens(_ link: URL, on style: ShellLayout.Style) -> SettingsForm {
            let form = place.form(for: UUID(), on: style, opensConnection: true, settings: settings)
            form.arrive(by: link)
            return form
        }
    }

    private static func device(connectedBy saved: ServerWorldCredentials?) throws -> Device {
        let written = Written()
        let defaults = try #require(UserDefaults(suiteName: "setup-link-\(UUID().uuidString)"))
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: false, bundledCredentials: { _ in nil },
            phoneProfileLoader: { .missing }, phoneProfileWriter: { _ in written.count += 1; return 0 })
        if let saved {
            #expect(settings.save(serverURLString: saved.urlString, readKey: saved.readKey, appWriteKey: saved.appWriteKey,
                                  notificationWriteKey: saved.notificationWriteKey, accountTag: saved.accountTag,
                                  appleUserID: saved.appleUserID))
        }
        return Device(settings: settings, written: written)
    }

    private static func link(_ credentials: ServerWorldCredentials) throws -> URL {
        let code = try SetupCode.encode(credentials)
        return try #require(URL(string: "ironroad://connect?code=" + code))
    }

    /// Whole, cut short, for a server nobody knows, able only to read, and with nothing in it.
    private static func links() throws -> [URL] {
        let elsewhere = ServerWorldCredentials(urlString: "https://elsewhere.invalid", readKey: "r", appWriteKey: "a", notificationWriteKey: "n")
        let reading = ServerWorldCredentials(urlString: another.urlString, readKey: "r", appWriteKey: "", notificationWriteKey: "")
        let whole = try link(another), short = String(whole.absoluteString.dropLast(30))
        return [whole, try #require(URL(string: short)), try link(elsewhere), try link(reading), try #require(URL(string: "ironroad://connect"))]
    }

    @Test("Opening any link leaves a connected iPhone and iPad exactly as they were, shared keys or signed in",
          arguments: [ShellLayout.Style.phone, .pad], [false, true])
    func openingChangesNothing(style: ShellLayout.Style, isSignedIn: Bool) throws {
        let device = try Self.device(connectedBy: isSignedIn ? Self.signedIn : Self.shared)
        let before = device.connection
        for link in try Self.links() {
            _ = device.opens(link, on: style)
            #expect(device.connection == before)
            device.place.wasFoldedAway()
            #expect(device.connection == before)
        }
    }

    @Test("Pressing a link's button on a connected device only asks, and Cancel leaves everything as it was",
          arguments: [ShellLayout.Style.phone, .pad], [false, true])
    func pressingAsks(style: ShellLayout.Style, isSignedIn: Bool) throws {
        let device = try Self.device(connectedBy: isSignedIn ? Self.signedIn : Self.shared)
        let before = device.connection, form = device.opens(try Self.link(Self.another), on: style)
        #expect(form.linked?.world == .dev)
        #expect(form.applyLinked() == .asksToReplace)
        #expect(form.linkedReplacement?.canWrite == true && form.typedReplacement == nil && !form.showsDeveloperSettings)
        #expect(device.connection == before)
        form.forgetLink()
        #expect(form.linked == nil && form.pendingReplacement == nil && device.connection == before)
        #expect(form.applyLinked() == .refused && device.connection == before)
    }

    @Test("Only a second press, on the question itself, replaces the connection")
    func secondPressReplaces() throws {
        let device = try Self.device(connectedBy: Self.shared)
        let form = device.opens(try Self.link(Self.another), on: .phone)
        #expect(form.applyLinked() == .asksToReplace)
        let version = try #require(form.linkedReplacement).configurationVersion
        #expect(form.applyLinked(replacingConfigurationVersion: version) == .connected(canWrite: true))
        #expect(device.settings.readKey == Self.another.readKey && form.linked == nil)
    }

    @Test("A question asked before the connection changed no longer replaces it")
    func staleQuestion() throws {
        let device = try Self.device(connectedBy: Self.shared)
        let form = device.opens(try Self.link(Self.another), on: .phone)
        #expect(form.applyLinked() == .asksToReplace)
        let version = try #require(form.linkedReplacement).configurationVersion
        let newer = Self.signedIn
        #expect(device.settings.save(serverURLString: newer.urlString, readKey: newer.readKey, appWriteKey: newer.appWriteKey,
                                     notificationWriteKey: newer.notificationWriteKey, accountTag: newer.accountTag, appleUserID: newer.appleUserID))
        let after = device.connection
        #expect(form.applyLinked(replacingConfigurationVersion: version) == .asksToReplace && device.connection == after)
        // The app tells the page that the connection changed, and the link goes with the old one.
        device.place.clear()
        #expect(form.linked == nil && form.pendingReplacement == nil && device.connection == after)
    }

    @Test("A link to the connection a device has already offers nothing to press")
    func sameConnection() throws {
        let device = try Self.device(connectedBy: Self.shared)
        let form = device.opens(try Self.link(Self.shared), on: .phone)
        #expect(form.linked == nil && form.setupCodeMessage == nil && !form.showsDeveloperSettings)
    }

    @Test("A new device connects with one press, and the code is never put in a field",
          arguments: [ShellLayout.Style.phone, .pad])
    func newDevice(style: ShellLayout.Style) throws {
        let device = try Self.device(connectedBy: nil)
        let form = device.opens(try Self.link(Self.shared), on: style)
        #expect(form.chosen == .connection && form.linked?.world == .production)
        #expect(form.setupCode.isEmpty && !form.showsDeveloperSettings && form.readKey.isEmpty)
        #expect(device.settings.configuration == nil && device.written.count == 0)
        #expect(form.applyLinked() == .connected(canWrite: true))
        #expect(device.settings.readKey == Self.shared.readKey && device.settings.writeConfiguration != nil && form.linked == nil)
    }

    @Test("A link that cannot be used says why where a setup code is pasted, and offers no button")
    func unusable() throws {
        let device = try Self.device(connectedBy: nil), links = try Self.links()
        for (link, reason) in [(links[1], SetupCode.DecodingError.truncated.description), (links[2], ConnectionCopy.linkElsewhere),
                               (links[4], SetupCode.DecodingError.wrongFormat.description)] {
            let form = device.opens(link, on: .phone)
            #expect(form.linked == nil && form.setupCodeFailed && form.setupCodeMessage == reason && form.showsDeveloperSettings)
        }
        #expect(device.settings.configuration == nil && device.written.count == 0)
    }

    @Test("A code that can only read says so once it has connected")
    func readOnly() throws {
        let device = try Self.device(connectedBy: nil)
        let form = device.opens(try Self.links()[3], on: .phone)
        #expect(form.applyLinked() == .connected(canWrite: false))
        #expect(form.showsDeveloperSettings && form.setupCodeMessage?.contains(ConnectionCopy.readOnlyCode) == true)
    }

    @Test("A link waits while Connection is opened again, and goes when Settings is folded away")
    func howLongItWaits() throws {
        let device = try Self.device(connectedBy: nil)
        _ = device.opens(try Self.link(Self.shared), on: .phone)
        let again = device.place.form(for: UUID(), on: .phone, opensConnection: true, settings: device.settings)
        #expect(again.linked?.world == .production)
        device.place.wasFoldedAway()
        #expect(again.linked == nil)
        #expect(device.place.form(for: UUID(), on: .phone, opensConnection: true, settings: device.settings).linked == nil)
    }

    @Test("A code half typed on iPad is still there beside a link's button, and its own question stays its own")
    func besideATypedCode() throws {
        let device = try Self.device(connectedBy: Self.shared), place = device.place
        place.form(for: UUID(), on: .pad, opensConnection: false, settings: device.settings).setupCode = "half"
        let form = device.opens(try Self.link(Self.another), on: .pad)
        #expect(form.setupCode == "half" && form.linked != nil)
        var typed = Self.another
        typed.readKey = "typed-read"
        let code = try SetupCode.encode(typed)
        #expect(form.apply(code) == .asksToReplace)
        #expect(form.typedReplacement != nil && form.linkedReplacement == nil)
    }
}
