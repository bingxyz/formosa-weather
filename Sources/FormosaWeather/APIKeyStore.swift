import Foundation
import Security

enum APIKeyStore {
    private static func query() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "formosa-weather.cwa",
            kSecAttrAccount as String: NSUserName()
        ]
    }

    static func read(allowInteraction: Bool) throws -> String {
        if allowInteraction { return try readItem() }

        // This is a file-based login keychain item created by the security CLI.
        var previous = DarwinBoolean(false)
        guard SecKeychainGetUserInteractionAllowed(&previous) == errSecSuccess,
              SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
            throw WeatherError.keychain
        }
        defer { SecKeychainSetUserInteractionAllowed(previous.boolValue) }
        return try readItem()
    }

    private static func readItem() throws -> String {
        var attributes = query()
        attributes[kSecReturnData as String] = true
        attributes[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &item)
        if status == errSecItemNotFound { throw WeatherError.missingKey }
        if status == errSecInteractionNotAllowed || status == errSecUserCanceled || status == errSecAuthFailed {
            throw WeatherError.keychainAccessRequired
        }
        guard status == errSecSuccess, let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else { throw WeatherError.keychain }
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw WeatherError.missingKey }
        return key
    }

    static func save(_ key: String) throws {
        let item = query()
        let data = Data(key.utf8)
        let update = [kSecValueData as String: data]
        var status = SecItemUpdate(item as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(item.merging(update) { _, new in new } as CFDictionary, nil)
            if status == errSecDuplicateItem {
                status = SecItemUpdate(item as CFDictionary, update as CFDictionary)
            }
        }
        guard status == errSecSuccess else { throw WeatherError.keychain }
    }

    static func remove() throws {
        let status = SecItemDelete(query() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw WeatherError.keychain }
    }
}
