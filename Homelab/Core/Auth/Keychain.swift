import Foundation
import Security

/// Minimale Keychain-wrapper (generic password, `kSecAttrAccessibleAfterFirstUnlock`), gedeeld door
/// de app en de widget-extensie.
///
/// - Service = bundle-id van de app (ook in de extensie), zodat beide hetzelfde item vinden.
/// - Schrijven gaat naar de gedeelde groep `<team>.<app-bundle-id>` (`SharedEnvironment.keychainGroup`);
///   lukt dat niet (geen recht), dan naar de standaardgroep, zoals vroeger.
/// - Lezen/wissen zonder groep: iOS zoekt dan in alle groepen waar dit proces bij mag.
enum Keychain {
    private static var service: String { SharedEnvironment.appBundleID }

    private static func base(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    static func set(_ data: Data, for key: String) {
        SecItemDelete(base(key) as CFDictionary)
        var add = base(key)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if let group = SharedEnvironment.keychainGroup {
            var shared = add
            shared[kSecAttrAccessGroup as String] = group
            if SecItemAdd(shared as CFDictionary, nil) == errSecSuccess { return }
        }
        SecItemAdd(add as CFDictionary, nil)
    }

    static func data(for key: String) -> Data? {
        var query = base(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    static func delete(_ key: String) {
        SecItemDelete(base(key) as CFDictionary)
    }
}
