import Foundation
import Security

struct WatchComplicationStore: Sendable {
    private var query: [String: Any]? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "IronroadComplicationKeychainGroup") as? String,
              !group.isEmpty, !group.contains("$(") else { return nil }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "uk.co.ollie.ironroad.complications",
                kSecAttrAccount as String: "current-context-v1",
                kSecAttrAccessGroup as String: group]
    }

    func load() -> WatchComplicationContext? {
        guard var query else { return nil }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let context = try? JSONDecoder().decode(WatchComplicationContext.self, from: data),
              context.isValid else { return nil }
        return context
    }

    @discardableResult
    func save(_ context: WatchComplicationContext?) -> Bool {
        guard let query else { return false }
        guard let context else {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard context.isValid, let data = try? JSONEncoder().encode(context) else { return false }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        let inserted = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        if inserted == errSecDuplicateItem {
            return SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecSuccess
        }
        return inserted == errSecSuccess
    }
}
