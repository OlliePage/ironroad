import IronroadCore
import Observation
import SwiftUI

/// Which settings page is open, and anything half typed on it.
@MainActor @Observable
final class SettingsPlace {
    @ObservationIgnored private var held: (presentation: UUID, form: SettingsForm)?
    #if DEBUG
    @ObservationIgnored private var openingWords: [String] = []
    #endif

    /// Everything typed or chosen for one showing of Settings. The iPhone
    /// starts a clean one each time Settings is folded away or CONNECT is
    /// pressed. An iPad stays on the page it was on, and CONNECT there turns to
    /// Connection without losing a setup code already half typed.
    func form(for presentation: UUID, on style: ShellLayout.Style, opensConnection: Bool,
              settings: ConnectionSettings) -> SettingsForm {
        if let held, held.presentation == presentation { return held.form }
        let form: SettingsForm
        if style == .pad, let old = held?.form {
            form = opensConnection ? SettingsForm(keeping: old, opens: .connection) : old
        } else {
            form = SettingsForm(settings: settings, opens: opensConnection ? .connection : nil)
        }
        #if DEBUG
        form.open(openingWords)
        openingWords = []
        #endif
        held = (presentation, form)
        return form
    }

    /// Folded away. An iPad keeps the page for next time, with anything half
    /// typed on it, but nobody should come back to the keys in plain sight or
    /// to a world that was only looked at.
    func wasFoldedAway() { held?.form.putAway() }

    /// The next showing starts clean on iPad too: a full setup code was
    /// accepted, and the player has gone Home with it.
    func startAfresh() { held = nil }

    /// Runs whenever the connection changes, a setup code typed on this very
    /// page included. So what belonged to the last account goes and the saved
    /// connection is read again, but the page stays open with its answer: for
    /// a code that can only read, that answer says what stays locked.
    func clear() { held?.form.forgetAccount() }

    #if DEBUG
    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open.
    func open(_ words: [String]) { openingWords = words }
    #endif
}

/// The state of Settings above the views that draw it, so turning the iPad or
/// narrowing its window changes only the layout. The fields hold access keys:
/// they live in memory alone and are never written, logged or restored.
@MainActor @Observable
final class SettingsForm {
    /// The page the player chose. Nil until then: an iPad shows a page of its
    /// own choosing meanwhile, and a narrowed window shows the list.
    var chosen: SettingsPage? { didSet { if oldValue == .bodyWeight, chosen != .bodyWeight { weight.dropUnusedPick() } } }

    var serverURLString = ""
    var readKey = ""
    var appWriteKey = ""
    var notificationWriteKey = ""
    /// Which world the fields describe. Seeded from the saved address so an
    /// existing profile opens on its own world instead of the first one.
    private(set) var selectedWorldID = ServerWorld.production.id
    /// The one thing worth pasting. Everything below it is filled in from
    /// this, so the ordinary way to connect is one paste and nothing else.
    var setupCode = ""
    /// What the last paste did, said in one line under the field. Not an
    /// alert: a wrong code is an ordinary thing to do and should not need
    /// dismissing.
    private(set) var setupCodeMessage: String?
    private(set) var setupCodeFailed = false
    var showsDeveloperSettings = false
    /// The welcome sent somebody here with a setup code. They get its field and
    /// no more: servers, addresses and keys are for whoever builds Ironroad.
    private var cameWithSetupCode = false
    var showsSetupCode: Bool { showsDeveloperSettings || cameWithSetupCode }
    /// What five taps on the build number last asked for on this device, and
    /// what to say of it while Settings stays open.
    private var developerChoice: Bool?
    private(set) var developerNote: String?
    @ObservationIgnored private var buildNumberTaps = 0
    @ObservationIgnored private let defaults: UserDefaults
    /// The three keys, hidden by default. They are still three keys and
    /// still separately scoped; nobody should have to look at them.
    var showsIndividualKeys = false
    struct PendingReplacement {
        let code: String
        let configurationVersion: Int
        let canWrite: Bool
    }
    var pendingReplacement: PendingReplacement?

    /// The fields were filled with a signed-in player's own keys, so neither
    /// they nor the address may be seen or changed.
    private(set) var hidesFields = false

    let weight: WeightEntry
    let cardio: HeartRateEntry
    @ObservationIgnored let signIn: PhoneSignIn

    @ObservationIgnored private let settings: ConnectionSettings

    init(settings: ConnectionSettings, opens page: SettingsPage? = nil, defaults: UserDefaults = .standard) {
        self.settings = settings
        self.defaults = defaults
        developerChoice = defaults.object(forKey: DeveloperSettingsDoor.choiceKey) as? Bool
        weight = WeightEntry()
        cardio = HeartRateEntry()
        signIn = .forThisLaunch(settings: settings)
        chosen = page
        readSavedConnection()
    }

    init(keeping old: SettingsForm, opens page: SettingsPage) {
        settings = old.settings
        defaults = old.defaults
        developerChoice = old.developerChoice
        chosen = page
        serverURLString = old.serverURLString
        readKey = old.readKey
        appWriteKey = old.appWriteKey
        notificationWriteKey = old.notificationWriteKey
        hidesFields = old.hidesFields
        signIn = old.signIn
        selectedWorldID = old.selectedWorldID
        setupCode = old.setupCode
        weight = old.weight
        cardio = old.cardio
    }

    private func readSavedConnection() {
        let world = ServerWorld.world(matching: settings.serverURLString)
            ?? ServerWorld.production
        selectedWorldID = world.id
        // A phone that has never been configured opens on the real world with
        // its address already in the box, which is the point of the picker.
        // A phone that has been configured shows what it is actually
        // connected to, never a remembered value that differs from it.
        if settings.serverURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fill(from: world)
        } else {
            fillFromSettings()
        }
    }

    private func fillFromSettings() {
        serverURLString = settings.serverURLString
        readKey = settings.readKey
        appWriteKey = settings.appWriteKey
        notificationWriteKey = settings.notificationWriteKey
        hidesFields = AccountTag.isPersonal(readKey)
    }

    /// The fields as remembered for `world`, or its address with the keys blank.
    private func fill(from world: ServerWorld) {
        let fields = settings.fields(for: world)
        serverURLString = fields.urlString
        readKey = fields.readKey
        appWriteKey = fields.appWriteKey
        notificationWriteKey = fields.notificationWriteKey
        hidesFields = AccountTag.isPersonal(readKey)
    }

    private var differsFromSaved: Bool {
        (serverURLString, readKey, appWriteKey, notificationWriteKey)
            != (settings.serverURLString, settings.readKey, settings.appWriteKey, settings.notificationWriteKey)
    }

    /// Settings is no longer in front: folded away, or on iPad left by the rail.
    func putAway() {
        showsDeveloperSettings = false
        cameWithSetupCode = false
        showsIndividualKeys = false
        (buildNumberTaps, developerNote) = (0, nil)
        forgetAnswer()
        signIn.putAway()
        weight.dropUnusedPick()
        if differsFromSaved { readSavedConnection() }
    }

    /// What the last code did, and the question it left, are of that moment only.
    private func forgetAnswer() {
        setupCodeMessage = nil
        setupCodeFailed = false
        pendingReplacement = nil
    }

    func forgetAccount() {
        weight.reset()
        cardio.reset()
        // A code or a save on this page has already put the new connection in the fields.
        guard differsFromSaved else { return }
        // Changed from somewhere else, so a code typed here was for the old one.
        setupCode = ""
        forgetAnswer()
        readSavedConnection()
    }

    // MARK: Moving between pages

    /// What the iPhone's stack holds. A half-typed number goes with its page,
    /// as it always has there.
    var phonePath: [SettingsPage] {
        get { SettingsList.phonePath(to: chosen) }
        set {
            guard newValue != phonePath else { return }
            chosen = newValue.last
            weight.reset()
            cardio.reset()
        }
    }

    // MARK: Connecting

    var selectedWorld: ServerWorld { ServerWorld.world(withID: selectedWorldID) ?? .production }

    var connectionLayout: ConnectionPageLayout { .init(bundledWorlds: settings.availableBundledWorlds) }

    var selectedBundledWorld: ServerWorld? {
        connectionLayout.worldChoices.first { $0.id == selectedWorldID }
            ?? connectionLayout.worldChoices.first
    }

    /// Choosing a world fills the fields. Nothing is connected until it is
    /// saved: this only changes what the boxes say.
    func selectWorld(_ id: String) {
        guard id != selectedWorldID else { return }
        selectedWorldID = id
        guard let world = ServerWorld.world(withID: id) else { return }
        pendingReplacement = nil
        signIn.putAway()
        fill(from: world)
    }

    // MARK: Developer settings

    /// Open, they are always on the page.
    var offersDeveloperSettings: Bool { showsDeveloperSettings || developerDoor.isOpen }

    private var developerDoor: DeveloperSettingsDoor {
        #if DEBUG
        let isDeveloperBuild = true
        #else
        let isDeveloperBuild = !settings.availableBundledWorlds.isEmpty
        #endif
        return DeveloperSettingsDoor(
            choice: developerChoice, isDeveloperBuild: isDeveloperBuild,
            isConnectedAnotherWay: !settings.isUnconnected && signedInWorld != .production,
            knowsTestWorld: settings.remembered(world: .dev) != nil)
    }

    func tapBuildNumber() {
        buildNumberTaps += 1
        guard buildNumberTaps == DeveloperSettingsDoor.tapsToTurn else { return }
        buildNumberTaps = 0
        let shows = !developerDoor.isOpen
        developerChoice = shows
        defaults.set(shows, forKey: DeveloperSettingsDoor.choiceKey)
        if !shows { showsDeveloperSettings = false }
        developerNote = shows ? SettingsCopy.developerShown : SettingsCopy.developerHidden
    }

    // MARK: Signing in with Apple

    /// The page's first line.
    var status: String {
        endedWorld == nil
            ? ConnectionPageLayout.statusLine(connectedURLString: settings.configuration?.url.absoluteString)
            : ConnectionCopy.signInEnded(on: DeviceWords.kind)
    }

    /// The welcome sent this player here for a setup code. The page also says
    /// why the server would not let them in, if that is the reason.
    func openSetupCode(for world: ServerWorld, saying problem: String?) {
        selectWorld(world.id)
        signIn.say(problem)
        cameWithSetupCode = true
    }

    private var signedInWorld: ServerWorld? {
        settings.isSignedIn ? ServerWorld.world(matching: settings.serverURLString) ?? .production : nil
    }

    /// The server ended the sign-in to this world, so the way back in stands
    /// first on the page.
    var endedWorld: ServerWorld? { settings.configuration == nil ? signedInWorld : nil }

    /// Where Apple's button leads, unless the player is signed in there already.
    /// That is Ironroad itself until Developer settings picks the test world.
    var worldToSignInTo: ServerWorld? { selectedWorld == signedInWorld ? endedWorld : selectedWorld }

    /// Only the test world lets the owner join again as somebody new.
    var worldToJoinAsNew: ServerWorld? { selectedWorld == .dev && signedInWorld != .dev ? .dev : nil }

    enum Answer: Equatable { case connected(canWrite: Bool), refused, asksToReplace }

    /// One paste connects: the code is decoded and saved at once, through
    /// the same save and remember calls as "Save connection". The fields and
    /// the picker then show what was saved.
    func apply(_ pasted: String, replacingConfigurationVersion: Int? = nil) -> Answer {
        switch SetupCodeConnector.connect(pasted, settings: settings,
                                         replacingConfigurationVersion: replacingConfigurationVersion) {
        case .connected(let summary, let canWrite):
            pendingReplacement = nil
            fillFromSettings()
            // Follow the address to its world, so the picker agrees with the
            // fields instead of contradicting them.
            if let world = ServerWorld.world(matching: serverURLString) { selectedWorldID = world.id }
            setupCodeFailed = false
            setupCodeMessage = canWrite ? summary : summary + " " + ConnectionCopy.readOnlyCode
            setupCode = ""
            return .connected(canWrite: canWrite)
        case .failed(let message):
            pendingReplacement = nil
            say(failure: message)
            return .refused
        case .confirmationRequired(_, let canWrite):
            setupCodeMessage = nil
            pendingReplacement = .init(code: pasted, configurationVersion: settings.configurationVersion,
                                       canWrite: canWrite)
            return .asksToReplace
        }
    }

    /// Uses the same validation, save boundary and version-bound replacement
    /// consent as paste. A picker change only previews.
    func applyBundled(_ world: ServerWorld) -> Answer {
        guard let code = try? SetupCode.encode(settings.fields(for: world)) else {
            say(failure: ConnectionCopy.bundledConnectionUnreadable)
            return .refused
        }
        let answer = apply(code)
        // Its question or its reason stands under Developer settings.
        if answer == .refused || answer == .asksToReplace { showsDeveloperSettings = true }
        return answer
    }

    func say(failure message: String) {
        setupCodeFailed = true
        setupCodeMessage = message
    }

    /// False when the fields were refused; `settings.persistenceErrorMessage` says why.
    func save() -> Bool {
        let credentials = settings.completing(ServerWorldCredentials(urlString: serverURLString,
            readKey: readKey, appWriteKey: appWriteKey, notificationWriteKey: notificationWriteKey))
        guard settings.save(serverURLString: credentials.urlString, readKey: credentials.readKey,
                            appWriteKey: credentials.appWriteKey, notificationWriteKey: credentials.notificationWriteKey,
                            accountTag: credentials.accountTag, appleUserID: credentials.appleUserID) else { return false }
        settings.remember(credentials, for: selectedWorld)
        forgetAnswer()
        return true
    }

    #if DEBUG
    /// Stands in for the live stores in a photograph.
    @ObservationIgnored private(set) var samples: PadSettingsSamples?

    fileprivate func open(_ words: [String]) {
        guard let first = words.first, let page = SettingsPage(rawValue: first) else { return }
        chosen = page
        if words.contains("sample") { samples = PadSettingsSamples() }
        // Harmless words where a key would be: a picture must never hold a real one.
        if words.contains("typed") || words.contains("refused") || words.contains("replace") { showsDeveloperSettings = true }
        if words.contains("code") { cameWithSetupCode = true }
        if words.contains("typed") { setupCode = "IRONROAD1-half-typed" }
        if words.contains("refused") { say(failure: "That does not look like a setup code. One starts with IRONROAD1.") }
        if words.contains("replace") { pendingReplacement = .init(code: "", configurationVersion: -1, canWrite: true) }
        if words.contains("developer") {
            showsDeveloperSettings = true
            showsIndividualKeys = true
            (readKey, appWriteKey, notificationWriteKey) = ("", "", "")
        }
        if words.contains("weight") { weight.kilogramsText = "82.3" }
    }
    #endif
}

/// A weight being typed in, and when it was measured.
@MainActor @Observable
final class WeightEntry {
    var kilogramsText = ""
    /// Nil until the player picks a time.
    private(set) var pickedAt: Date?
    /// The iPhone's page opens on the moment it was opened. An iPad's can
    /// stand open all day, so there an unpicked time means now.
    private var openedAt = Date()
    /// The first of the month the calendar shows, or nil for the measurement's own.
    var month: Date?
    var showsMonth = false
    /// The reading last sent from here. Its weight stays in the box until it is
    /// confirmed, which can be while another page is in front.
    var sentReadingID: String?

    var phoneMeasuredAt: Date {
        get { pickedAt ?? openedAt }
        set { pickedAt = newValue }
    }

    func measuredAt(now: Date) -> Date { min(pickedAt ?? now, now) }
    func pick(_ date: Date) { pickedAt = date }

    /// The iPad's page is going away, perhaps because its window has just
    /// become an iPhone's. That page starts from this moment.
    func padDidClose() { openedAt = Date() }

    /// A time picked for a weight that was never typed is not the next one's.
    func dropUnusedPick() { if kilogramsText.isEmpty { reset() } }

    /// Empties the box for the next reading once its own has been taken.
    func wasConfirmed(_ readingID: String?) {
        if let readingID, readingID == sentReadingID { reset() }
    }

    func reset() {
        kilogramsText = ""
        sentReadingID = nil
        pickedAt = nil
        openedAt = Date()
        month = nil
        showsMonth = false
    }
}

/// Heart rates typed but not yet applied. Applied only by "Use", so a
/// half-typed number never changes the scoring.
@MainActor @Observable
final class HeartRateEntry {
    var maximum = ""
    var resting = ""

    func reset() {
        maximum = ""
        resting = ""
    }
}
