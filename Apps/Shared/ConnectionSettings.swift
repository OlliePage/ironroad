import Combine
import Foundation
import Security
@preconcurrency import WatchConnectivity

/// The endpoint and credential used by the read-only app client.
///
/// The ordinary URL preference is stored in defaults. Each device keeps the
/// read key in its own device-only Keychain; the phone sends the latest saved
/// configuration to its paired watch through WatchConnectivity.
@MainActor
final class ConnectionSettings: NSObject, ObservableObject {
    private enum Keys {
        static let serverURL = "fitnessxp.serverURL"
        static let keychainAccount = "fitnessxp.readKey"
        static let keychainService = "fitnessxp"
        static let contextServerURL = "serverURL"
        static let contextReadKey = "readKey"
    }

    @Published var serverURLString: String
    @Published var readKey: String
    /// Changes only when a complete configuration is explicitly saved or is
    /// received by the watch, so views do not fetch for every typed character.
    @Published private(set) var configurationVersion = 0
    @Published private(set) var persistenceErrorMessage: String?

    private let defaults: UserDefaults
    private var connectivitySession: WCSession?
    /// The values known to have reached durable storage. Keeping this separate
    /// from the editable published values means an unchanged credential never
    /// has to be written to Keychain again just to close Settings.
    private var persistedServerURLString: String
    private var persistedReadKey: String

    override convenience init() {
        self.init(defaults: .standard, activatesConnectivity: true, loadsStoredValues: true)
    }

    init(
        defaults: UserDefaults,
        activatesConnectivity: Bool,
        loadsStoredValues: Bool
    ) {
        let storedServerURLString = loadsStoredValues
            ? defaults.string(forKey: Keys.serverURL) ?? ""
            : ""
        let storedReadKey = loadsStoredValues ? Self.loadKey() ?? "" : ""

        self.defaults = defaults
        self.serverURLString = storedServerURLString
        self.readKey = storedReadKey
        self.persistedServerURLString = storedServerURLString
        self.persistedReadKey = storedReadKey
        super.init()

        guard activatesConnectivity, WCSession.isSupported() else { return }
        let session = WCSession.default
        connectivitySession = session
        session.delegate = self
        session.activate()
    }

    static func preview() -> ConnectionSettings {
        ConnectionSettings(
            defaults: .standard,
            activatesConnectivity: false,
            loadsStoredValues: false
        )
    }

    /// A complete configuration. Production reads are HTTPS-only because the
    /// access key grants access to personal training history.
    var configuration: (url: URL, key: String)? {
        let key = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty,
              let url = Self.validatedHTTPSURL(from: serverURLString)
        else { return nil }
        return (url, key)
    }

    /// A valid cache scope can exist even when the key has been removed, so a
    /// credential problem does not erase the last known grid.
    var cacheBaseURL: URL? {
        Self.validatedHTTPSURL(from: serverURLString)
    }

    @discardableResult
    func save() -> Bool {
        save(serverURLString: serverURLString, readKey: readKey)
    }

    /// Validates and atomically applies a Settings draft. Published values do
    /// not change until the credential is safely in Keychain, so cancelling a
    /// sheet or a failed save cannot break the active connection in memory.
    @discardableResult
    func save(serverURLString: String, readKey: String) -> Bool {
        let urlString = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = readKey.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !key.isEmpty else {
            persistenceErrorMessage = "Enter the access key."
            return false
        }
        guard Self.validatedHTTPSURL(from: urlString) != nil else {
            persistenceErrorMessage = "Enter a valid HTTPS server address."
            return false
        }

        // URL-only edits belong in defaults and do not require touching an
        // already-secure Keychain item. An entirely unchanged draft is also a
        // successful save, which makes Done reliable for existing settings.
        if key != persistedReadKey {
            let status = Self.storeKey(key)
            guard status == errSecSuccess else {
                persistenceErrorMessage = Self.keychainErrorMessage(for: status)
                return false
            }
        }

        let didChange = self.serverURLString != urlString
            || self.readKey != key
            || persistedServerURLString != urlString
            || persistedReadKey != key
        self.serverURLString = urlString
        self.readKey = key
        defaults.set(urlString, forKey: Keys.serverURL)
        persistedServerURLString = urlString
        persistedReadKey = key
        persistenceErrorMessage = nil
        if didChange {
            configurationVersion &+= 1
            sendConfigurationToWatch()
        }
        return true
    }

    private func applyTransferredConfiguration(serverURL: String, readKey: String) {
        let urlString = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = readKey.trimmingCharacters(in: .whitespacesAndNewlines)
        // A saved invalid or empty phone configuration deliberately clears the
        // watch credential instead of leaving an old key active indefinitely.
        let storedKey = Self.validatedHTTPSURL(from: urlString) == nil ? "" : key
        guard serverURLString != urlString
                || self.readKey != storedKey
                || persistedServerURLString != urlString
                || persistedReadKey != storedKey
        else { return }
        let status = storedKey == persistedReadKey ? errSecSuccess : Self.storeKey(storedKey)
        guard status == errSecSuccess else {
            persistenceErrorMessage = Self.keychainErrorMessage(for: status)
            configurationVersion &+= 1
            return
        }

        serverURLString = urlString
        self.readKey = storedKey
        defaults.set(urlString, forKey: Keys.serverURL)
        persistedServerURLString = urlString
        persistedReadKey = storedKey
        persistenceErrorMessage = nil
        configurationVersion &+= 1
    }

    private func sendConfigurationToWatch() {
        #if os(iOS)
            guard let session = connectivitySession else { return }
            let context = [
                Keys.contextServerURL:
                    serverURLString.trimmingCharacters(in: .whitespacesAndNewlines),
                Keys.contextReadKey:
                    readKey.trimmingCharacters(in: .whitespacesAndNewlines)
            ]
            do {
                try session.updateApplicationContext(context)
            } catch {
                // The latest context is sent again when the session activates.
                // Phone reads remain usable even when no watch is paired.
            }
            if session.isReachable {
                // Application context is the durable latest-state channel;
                // this message makes a running watch update immediately.
                session.sendMessage(context, replyHandler: nil) { _ in }
            }
        #endif
    }

    private static func validatedHTTPSURL(from value: String) -> URL? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value),
              url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false,
              url.user == nil,
              url.password == nil,
              url.query == nil,
              url.fragment == nil
        else { return nil }
        return url
    }

    private static func loadKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keys.keychainService,
            kSecAttrAccount as String: Keys.keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func storeKey(_ key: String) -> OSStatus {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Keys.keychainService,
            kSecAttrAccount as String: Keys.keychainAccount
        ]
        guard !key.isEmpty else {
            let status = SecItemDelete(base as CFDictionary)
            return status == errSecItemNotFound ? errSecSuccess : status
        }

        let attributes: [String: Any] = [
            kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return errSecSuccess }
        guard updateStatus == errSecItemNotFound else { return updateStatus }

        var insert = base
        insert.merge(attributes) { _, new in new }
        let insertStatus = SecItemAdd(insert as CFDictionary, nil)
        guard insertStatus == errSecDuplicateItem else { return insertStatus }

        // Another process may have inserted the item between the update and
        // add. Retrying the update makes the upsert race-safe.
        return SecItemUpdate(base as CFDictionary, attributes as CFDictionary)
    }

    private static func keychainErrorMessage(for status: OSStatus) -> String {
        if status == errSecMissingEntitlement {
            return "The access key couldn't be saved securely because this app build doesn't have Keychain access. Run a normally signed Simulator build from Xcode, then try again."
        }

        let detail = SecCopyErrorMessageString(status, nil) as String?
        if let detail {
            return "The access key couldn't be saved to the Keychain (\(detail)). Try again."
        }
        return "The access key couldn't be saved to the Keychain (error \(status)). Try again."
    }
}

extension ConnectionSettings: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard error == nil, activationState == .activated else { return }

        #if os(iOS)
            Task { @MainActor [weak self] in
                self?.sendConfigurationToWatch()
            }
        #else
            receive(applicationContext: session.receivedApplicationContext)
        #endif
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        receive(applicationContext: applicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(applicationContext: message)
    }

    private nonisolated func receive(applicationContext: [String: Any]) {
        guard let serverURL = applicationContext[Keys.contextServerURL] as? String,
              let readKey = applicationContext[Keys.contextReadKey] as? String
        else { return }
        Task { @MainActor [weak self] in
            self?.applyTransferredConfiguration(serverURL: serverURL, readKey: readKey)
        }
    }

    #if os(iOS)
        nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

        nonisolated func sessionDidDeactivate(_ session: WCSession) {
            session.activate()
        }
    #endif
}
