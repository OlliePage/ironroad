import Foundation

/// App-wide presentation preference, never an account credential. A source
/// identifies one phone installation; its revision orders both WC channels.
public struct AppSoundPreferenceTransfer: Codable, Sendable, Equatable {
    public let sourceID: UUID
    public let revision: Int64
    public let enabled: Bool

    public init(sourceID: UUID, revision: Int64, enabled: Bool) {
        self.sourceID = sourceID
        self.revision = revision
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey { case sourceID, revision, enabled }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sourceID = try values.decode(UUID.self, forKey: .sourceID)
        revision = try values.decode(Int64.self, forKey: .revision)
        enabled = try values.decode(Bool.self, forKey: .enabled)
        guard revision >= 0 else {
            throw DecodingError.dataCorruptedError(forKey: .revision, in: values,
                debugDescription: "A Sound revision cannot be negative.")
        }
    }
}

@MainActor
public final class AppSoundPreferenceStore {
    /// Keep the shipped key so both saved choices survive the Sound rename.
    public static let enabledKey = "diaryCelebrationSoundsEnabled"
    public static let phoneStateKey = "ironroad.sound.phone.v1"
    private static let watchStateKey = "ironroad.sound.watch.v1"
    public enum Role { case phone, watch }

    private let defaults: UserDefaults
    private let role: Role
    private var state: AppSoundPreferenceTransfer?
    public private(set) var isEnabled: Bool
    public var transfer: AppSoundPreferenceTransfer? { role == .phone ? state : nil }

    public init(defaults: UserDefaults, role: Role) {
        self.defaults = defaults
        self.role = role
        let key = role == .phone ? Self.phoneStateKey : Self.watchStateKey
        state = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(AppSoundPreferenceTransfer.self, from: $0) }
        isEnabled = state?.enabled ?? defaults.bool(forKey: Self.enabledKey)
        if role == .phone {
            // An older phone build can still write the shipped key. Keep
            // that owner choice and publish it as a new ordered revision.
            let existingChoice = defaults.object(forKey: Self.enabledKey).map { _ in
                defaults.bool(forKey: Self.enabledKey)
            } ?? isEnabled
            if let previous = state, previous.enabled != existingChoice {
                state = previous.revision < Int64.max
                    ? .init(sourceID: previous.sourceID, revision: previous.revision + 1, enabled: existingChoice)
                    : .init(sourceID: UUID(), revision: 0, enabled: existingChoice)
            } else if state == nil {
                state = .init(sourceID: UUID(), revision: 0, enabled: existingChoice)
            }
        }
        // Watch has no local writer: its accepted complete record repairs
        // the compatibility key after an interrupted persistence operation.
        if let state { persist(state) }
    }

    @discardableResult
    public func setEnabled(_ enabled: Bool) -> Bool {
        guard role == .phone, let state, enabled != state.enabled,
              state.revision < Int64.max else { return false }
        persist(.init(sourceID: state.sourceID, revision: state.revision + 1, enabled: enabled))
        return true
    }

    /// Only the reply to the currently outstanding WC request can establish
    /// a different phone installation. Cached contexts cannot retire or
    /// reinstate a source; same-source updates must always advance revision.
    @discardableResult
    public func receive(_ incoming: AppSoundPreferenceTransfer, confirmedCurrentPhone: Bool) -> Bool {
        guard role == .watch, incoming.revision >= 0 else { return false }
        if let state, state.sourceID == incoming.sourceID {
            guard incoming.revision > state.revision else { return false }
        } else {
            guard confirmedCurrentPhone else { return false }
        }
        persist(incoming)
        return true
    }

    private func persist(_ value: AppSoundPreferenceTransfer) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: role == .phone ? Self.phoneStateKey : Self.watchStateKey)
        defaults.set(value.enabled, forKey: Self.enabledKey)
        state = value
        isEnabled = value.enabled
    }
}
