import Foundation
import Security

/// La clé API Claude dans le trousseau de l'iPhone (jamais dans un fichier, jamais affichée ni journalisée).
enum Keychain {
    private static let base: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "app.askclaude.watch",
        kSecAttrAccount as String: "anthropic-api-key",
    ]

    static var apiKey: String? {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    @discardableResult
    static func setApiKey(_ key: String?) -> Bool {
        SecItemDelete(base as CFDictionary)
        guard let key, !key.isEmpty else { return true }
        var q = base
        q[kSecValueData as String] = Data(key.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
