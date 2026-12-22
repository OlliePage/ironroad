import Foundation

/// Which way Sleep recovery is set when an account's Energy opens, and what a
/// tap on its switch saves.
///
/// The setting lives in the account's Energy file. A missing or damaged file
/// is replaced by a new one at 100 Energy, with nothing carried over from the
/// old one. The player's own on/off choice has to outlive that, so each tap is
/// also saved here against its account:
/// - a valid Energy file always wins over the saved choice;
/// - only a tap saves a choice, opening an account never does;
/// - one account's choice never reaches another;
/// - the "unconfigured" profile saves no choice and uses none.
public struct SleepRecoverySettingPolicy: Sendable, Equatable {
    /// The last tap for each account, by `RecoveryEnergyScopeIdentity`.
    public private(set) var choices: [String: Bool]
    /// The one value earlier builds kept for the whole phone, until the first
    /// account to open settles it.
    public private(set) var phoneWideValue: Bool?

    public init(choices: [String: Bool] = [:], phoneWideValue: Bool? = nil) {
        self.choices = choices
        self.phoneWideValue = phoneWideValue
    }

    /// The setting an account's Energy opens with. `inFile` is what its Energy
    /// file says, or nil when there is no file to trust and a new one starts.
    public mutating func open(inFile: Bool?, scope: String, anotherFileMayBeOn: Bool) -> Bool {
        guard scope != RecoveryEnergyScopeIdentity.unconfigured else { return inFile ?? false }
        settlePhoneWideValue(inFile: inFile, scope: scope, anotherFileMayBeOn: anotherFileMayBeOn)
        return inFile ?? choices[scope] ?? false
    }

    public mutating func recordTap(_ enabled: Bool, scope: String) {
        guard scope != RecoveryEnergyScopeIdentity.unconfigured else { return }
        choices[scope] = enabled
    }

    /// For a launch before any account has opened, which can be a background
    /// one: whether sleep is worth listening for at all.
    public var isOnForAnyAccount: Bool {
        phoneWideValue == true || choices.values.contains(true)
    }

    /// Earlier builds wrote the phone-wide value every time a file opened, so
    /// it is the setting of whichever file opened last. The first account to
    /// open settles it, once:
    /// - a valid file is right about its own account, so its setting becomes
    ///   that account's saved choice, whatever the old value says;
    /// - with no file to trust, an old "on" is taken only if no other Energy
    ///   file on this phone is on, since one that is could have written it;
    /// - an old "off" is never taken. It may be the false one those builds
    ///   wrote when they replaced a lost file, and nothing tells the two
    ///   apart, so that player has to switch sleep on once more.
    private mutating func settlePhoneWideValue(inFile: Bool?, scope: String, anotherFileMayBeOn: Bool) {
        guard let phoneWideValue else { return }
        self.phoneWideValue = nil
        if let inFile {
            choices[scope] = inFile
        } else if phoneWideValue, choices[scope] == nil, !anotherFileMayBeOn {
            choices[scope] = true
        }
    }

    /// The Settings switch while a tap is being saved. The save can wait many
    /// seconds behind a refresh. Without this the switch sprang back to the
    /// saved setting meanwhile, and a second tap could ask for the opposite.
    public struct PendingTap: Sendable, Equatable {
        private var requested: Bool?

        public init() {}

        public var isPending: Bool { requested != nil }

        /// False while an earlier tap is still being saved: ignore this one.
        public mutating func begin(_ enabled: Bool) -> Bool {
            guard requested == nil else { return false }
            requested = enabled
            return true
        }

        /// What the switch shows.
        public func shows(saved: Bool) -> Bool { requested ?? saved }

        /// The save succeeded or failed; either way the saved setting is true.
        public mutating func finish() { requested = nil }
    }
}

extension SleepRecoverySettingPolicy {
    static let choicesKey = "ironroad.sleepRecoveryChoices.v1"
    /// The shipped key, read so that an existing player's setting is settled.
    static let phoneWideKey = "ironroad.sleepRecoveryEnabled"

    public init(defaults: UserDefaults) {
        self.init(
            choices: defaults.data(forKey: Self.choicesKey)
                .flatMap { try? JSONDecoder().decode([String: Bool].self, from: $0) } ?? [:],
            phoneWideValue: defaults.object(forKey: Self.phoneWideKey)
                .map { _ in defaults.bool(forKey: Self.phoneWideKey) })
    }

    /// Reads, changes and saves in one step. No change means no write.
    @discardableResult
    public static func update<Result>(in defaults: UserDefaults, _ change: (inout Self) -> Result) -> Result {
        let saved = Self(defaults: defaults)
        var policy = saved
        let result = change(&policy)
        guard policy != saved, let choices = try? JSONEncoder().encode(policy.choices) else { return result }
        // Choices first: if the app stops between the two writes, the old value
        // is still there to be settled again.
        defaults.set(choices, forKey: choicesKey)
        if policy.phoneWideValue == nil { defaults.removeObject(forKey: phoneWideKey) }
        return result
    }
}
