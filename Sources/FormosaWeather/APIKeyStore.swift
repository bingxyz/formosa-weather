import Foundation
import Security

enum APIKeyStore {
    enum Entry: String, Sendable {
        case app = "tw.formosa-weather.app.cwa"
        case legacy = "formosa-weather.cwa"
    }

    private static func query(_ entry: Entry) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: entry.rawValue,
            kSecAttrAccount as String: NSUserName()
        ]
    }

    static func hasLegacyKey() -> Bool {
        (try? withoutInteraction {
            SecItemCopyMatching(query(.legacy) as CFDictionary, nil) == errSecSuccess
        }) ?? false
    }

    static func read(_ entry: Entry, allowInteraction: Bool) throws -> String {
        if allowInteraction { return try readItem(entry) }
        return try withoutInteraction { try readItem(entry) }
    }

    private static func withoutInteraction<Value>(_ operation: () throws -> Value) throws -> Value {
        // File-based login keychain items use the Keychain Services interaction setting.
        var previous = DarwinBoolean(false)
        guard SecKeychainGetUserInteractionAllowed(&previous) == errSecSuccess,
              SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
            throw WeatherError.keychain
        }
        defer { SecKeychainSetUserInteractionAllowed(previous.boolValue) }
        return try operation()
    }

    private static func readItem(_ entry: Entry) throws -> String {
        var attributes = query(entry)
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
        let item = query(.app)
        let data = Data(key.utf8)
        var attributes = item
        attributes[kSecValueData as String] = data
        var status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let update = [kSecValueData as String: data]
            status = SecItemUpdate(item as CFDictionary, update as CFDictionary)
        }
        guard status == errSecSuccess else { throw WeatherError.keychain }
    }

    static func remove() throws {
        let status = SecItemDelete(query(.app) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw WeatherError.keychain }
    }
}
