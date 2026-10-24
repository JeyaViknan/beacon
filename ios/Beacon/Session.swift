import Foundation
import Observation
import Security

/// The login token lives in the Keychain (this device only), its expiry in UserDefaults.
enum TokenStore {
    private static let service = "com.jeyaviknan.beacon"
    private static let account = "jwt"
    private static let expiryKey = "tokenExpiresAt"

    static var token: String? {
        if let expiry = UserDefaults.standard.object(forKey: expiryKey) as? Date, expiry < .now {
            clear()
            return nil
        }
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String, expiresAt: Date) {
        clear()
        var query = baseQuery
        query[kSecValueData as String] = Data(token.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
        UserDefaults.standard.set(expiresAt, forKey: expiryKey)
    }

    static func clear() {
        SecItemDelete(baseQuery as CFDictionary)
        UserDefaults.standard.removeObject(forKey: expiryKey)
    }

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
}

@MainActor
@Observable
final class Session {
    private(set) var isLoggedIn: Bool

    init() {
        isLoggedIn = Config.mock || TokenStore.token != nil
        API.shared.onUnauthorized = { [weak self] in self?.logOut() }
    }

    func logIn(password: String) async throws {
        let reply: LoginResponse = try await API.shared.send("POST", "/auth/login", body: ["password": password])
        TokenStore.save(reply.token, expiresAt: reply.expiresAt)
        isLoggedIn = true
    }

    func logOut() {
        TokenStore.clear()
        isLoggedIn = false
    }
}

/// Status and products, shared by the Status tab and the Incidents tab's badge.
@MainActor
@Observable
final class StatusStore {
    private(set) var summary: Summary?
    private(set) var products: [ProductSummary] = []
    private(set) var updatedAt: Date?
    private(set) var error: String?
    private(set) var loaded = false

    var openIncidents: Int { products.filter(\.openIncident).count }

    func refresh() async {
        do {
            async let s: Summary = API.shared.get("/summary")
            async let p: [ProductSummary] = API.shared.get("/products")
            (summary, products) = try await (s, p)
            updatedAt = .now
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }

    /// Refresh every 30 s while the view that calls this is on screen (the probes run every minute).
    func keepFresh() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(30))
        }
    }
}
