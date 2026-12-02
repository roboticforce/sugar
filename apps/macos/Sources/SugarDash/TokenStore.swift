import Foundation
import Security

/// Persistence for the optional remote dashboard bearer token.
///
/// The app never writes the token to `UserDefaults`, logs, diagnostics or the
/// activity spine. The shipping implementation uses the macOS Keychain; tests
/// inject `InMemoryTokenStore` so they never touch a real keychain item.
protocol TokenStore: AnyObject {
    func loadToken() -> String?
    /// Saves (or replaces) the token. Returns false when secure persistence was
    /// unavailable; the app keeps the token for this session and warns the user.
    @discardableResult
    func saveToken(_ token: String) -> Bool
    func clearToken()
}

/// Keychain-backed token storage, scoped to this app's bundle identifier.
///
/// `kSecAttrAccessibleAfterFirstUnlock` keeps the token available to the app
/// after login without requiring the user to unlock the keychain for every
/// request. Tokens are never surfaced in the UI after being saved (the field is
/// write-only; clearing is explicit).
final class KeychainTokenStore: TokenStore {
    private let service: String
    private let account = "dashboard-api-token"

    init(service: String = "io.roboticforce.sugardash") {
        self.service = service
    }

    func loadToken() -> String? {
        var query: [String: Any] = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let token = String(data: data, encoding: .utf8) else {
            return nil
        }
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    @discardableResult
    func saveToken(_ token: String) -> Bool {
        let cleaned = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            clearToken()
            return true
        }
        guard let data = cleaned.data(using: .utf8) else { return false }

        var lookup: [String: Any] = baseQuery
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var existing: CFTypeRef?
        let lookupStatus = SecItemCopyMatching(lookup as CFDictionary, &existing)

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]

        if lookupStatus == errSecSuccess {
            let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
            return status == errSecSuccess
        }

        var add = baseQuery
        for (key, value) in attributes {
            add[key] = value
        }
        let status = SecItemAdd(add as CFDictionary, nil)
        return status == errSecSuccess
    }

    func clearToken() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

/// Test/offline token store. Not used by the shipped app.
final class InMemoryTokenStore: TokenStore {
    private(set) var storedToken: String?
    var saveSucceeds = true

    init(initial: String? = nil) {
        storedToken = initial
    }

    func loadToken() -> String? { storedToken }

    @discardableResult
    func saveToken(_ token: String) -> Bool {
        storedToken = token
        return saveSucceeds
    }

    func clearToken() {
        storedToken = nil
    }
}
