import Combine
import Foundation
import Security

@MainActor
final class SupabaseAuth: ObservableObject {
    static let shared = SupabaseAuth()

    @Published private(set) var email: String?
    @Published private(set) var avatarURL: URL?
    @Published private(set) var displayName: String?
    @Published private(set) var carbyneUsername: String?
    @Published private(set) var isSignedIn = false
    @Published private(set) var savedAccounts: [SavedAccount] = []
    @Published private(set) var activeAccountID: String?

    struct SavedAccount: Identifiable, Equatable {
        let id: String
        let email: String?
        let avatarURL: URL?
    }

    private let projectURL = URL(string: "https://vezpcrvdswyvcwdzyxnr.supabase.co")!
    // Supabase publishable keys are designed for use in client applications.
    private let publishableKey = "sb_publishable_M--uSWMfn3aXRzCf_9DceA_M1ttIkz4"
    private let keychainService = "com.caIyxio.vinyl.auth"
    private let keychainAccount = "session"
    private let accountsKeychainAccount = "accounts"

    private struct Credentials: Codable {
        let accessToken: String
        let refreshToken: String
        let expiresAt: Date
        let email: String?
        let userID: String?
        let avatarURL: URL?

        var identityKey: String {
            userID ?? email?.lowercased() ?? "unknown-account"
        }
    }

    private struct AuthUser: Decodable {
        let id: String?
        let email: String?
    }

    private struct CarbyneProfile: Decodable {
        let avatar_path: String?
        let display_name: String?
        let username: String?
    }

    private struct AuthResponse: Decodable {
        let access_token: String?
        let refresh_token: String?
        let expires_in: Double?
        let user: AuthUser?
    }

    private struct AuthError: Decodable {
        let msg: String?
        let message: String?
        let error_description: String?
    }

    private init() {
        savedAccounts = loadSavedAccounts().map(makeSavedAccount)
        Task { await restoreSession() }
    }

    func signUp(email: String, password: String) async throws -> Bool {
        let payload = try await request(
            path: "/auth/v1/signup",
            body: ["email": email, "password": password]
        )
        guard let access = payload.access_token,
              let refresh = payload.refresh_token else {
            return false
        }
        save(Credentials(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: Date().addingTimeInterval(payload.expires_in ?? 3600),
            email: payload.user?.email ?? email,
            userID: payload.user?.id,
            avatarURL: await fetchCarbyneAvatar(userID: payload.user?.id, accessToken: access)
        ))
        await refreshCarbyneProfile()
        return true
    }

    func signIn(email: String, password: String) async throws {
        let payload = try await request(
            path: "/auth/v1/token?grant_type=password",
            body: ["email": email, "password": password]
        )
        guard let access = payload.access_token,
              let refresh = payload.refresh_token else {
            throw AuthFailure(message: "Supabase did not return a session. Try again.")
        }
        save(Credentials(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: Date().addingTimeInterval(payload.expires_in ?? 3600),
            email: payload.user?.email ?? email,
            userID: payload.user?.id,
            avatarURL: await fetchCarbyneAvatar(userID: payload.user?.id, accessToken: access)
        ))
        await refreshCarbyneProfile()
    }

    func signOut() async {
        if let credentials = loadActiveSession() {
            var request = URLRequest(url: projectURL.appendingPathComponent("auth/v1/logout"))
            request.httpMethod = "POST"
            request.setValue(publishableKey, forHTTPHeaderField: "apikey")
            request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
            _ = try? await URLSession.shared.data(for: request)
            removeSavedAccount(credentials.identityKey)
        }
        clearActiveSession()
    }

    // Keeps saved sessions on this device and returns to the welcome screen so another
    // account can be added without signing out the existing accounts on the server.
    func prepareToAddAccount() {
        clearActiveSession()
    }

    func switchAccount(to accountID: String) async throws {
        guard var credentials = loadSavedAccounts().first(where: { $0.identityKey == accountID }) else {
            throw AuthFailure(message: "That account is no longer saved on this device.")
        }

        if credentials.expiresAt.timeIntervalSinceNow <= 60 {
            let payload = try await request(
                path: "/auth/v1/token?grant_type=refresh_token",
                body: ["refresh_token": credentials.refreshToken]
            )
            guard let access = payload.access_token,
                  let refresh = payload.refresh_token else {
                removeSavedAccount(accountID)
                throw AuthFailure(message: "This account's session expired. Please log in again.")
            }
            credentials = Credentials(
                accessToken: access,
                refreshToken: refresh,
                expiresAt: Date().addingTimeInterval(payload.expires_in ?? 3600),
                email: payload.user?.email ?? credentials.email,
                userID: payload.user?.id ?? credentials.userID,
                avatarURL: await fetchCarbyneAvatar(
                    userID: payload.user?.id ?? credentials.userID,
                    accessToken: access
                ) ?? credentials.avatarURL
            )
        }

        save(credentials)
        await refreshCarbyneProfile()
    }

    private func restoreSession() async {
        savedAccounts = loadSavedAccounts().map(makeSavedAccount)
        guard let credentials = loadActiveSession() else { return }

        if credentials.expiresAt.timeIntervalSinceNow > 60 {
            let latestAvatar = await fetchCarbyneAvatar(userID: credentials.userID, accessToken: credentials.accessToken) ?? credentials.avatarURL
            save(Credentials(
                accessToken: credentials.accessToken,
                refreshToken: credentials.refreshToken,
                expiresAt: credentials.expiresAt,
                email: credentials.email,
                userID: credentials.userID,
                avatarURL: latestAvatar
            ))
            await refreshCarbyneProfile()
            return
        }

        do {
            let payload = try await request(
                path: "/auth/v1/token?grant_type=refresh_token",
                body: ["refresh_token": credentials.refreshToken]
            )
            guard let access = payload.access_token,
                  let refresh = payload.refresh_token else {
                removeSavedAccount(credentials.identityKey)
                clearActiveSession()
                return
            }
            save(Credentials(
                accessToken: access,
                refreshToken: refresh,
                expiresAt: Date().addingTimeInterval(payload.expires_in ?? 3600),
                email: payload.user?.email ?? credentials.email,
                userID: payload.user?.id ?? credentials.userID,
                avatarURL: await fetchCarbyneAvatar(userID: payload.user?.id ?? credentials.userID, accessToken: access) ?? credentials.avatarURL
            ))
            await refreshCarbyneProfile()
        } catch {
            removeSavedAccount(credentials.identityKey)
            clearActiveSession()
        }
    }

    private func request(path: String, body: [String: String]) async throws -> AuthResponse {
        let routeParts = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var components = URLComponents(url: projectURL.appendingPathComponent(String(routeParts[0])), resolvingAgainstBaseURL: false)!
        if routeParts.count == 2 {
            components.percentEncodedQuery = String(routeParts[1])
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.setValue(publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AuthFailure(message: "The server returned an invalid response.")
        }
        guard (200...299).contains(http.statusCode) else {
            let detail = try? JSONDecoder().decode(AuthError.self, from: data)
            throw AuthFailure(message:
                detail?.msg ?? detail?.message ?? detail?.error_description
                ?? "Authentication failed (\(http.statusCode))."
            )
        }
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }

    func refreshCarbyneProfile() async {
        guard let stored = loadActiveSession() else { return }
        if stored.expiresAt.timeIntervalSinceNow <= 60 {
            await restoreSession()
        }
        guard let credentials = loadActiveSession(),
              let userID = credentials.userID,
              var components = URLComponents(url: projectURL.appendingPathComponent("rest/v1/profiles"), resolvingAgainstBaseURL: false) else { return }
        components.queryItems = [
            URLQueryItem(name: "select", value: "avatar_path,display_name,username"),
            URLQueryItem(name: "id", value: "eq." + userID)
        ]
        guard let url = components.url else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer " + credentials.accessToken, forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let profiles = try? JSONDecoder().decode([CarbyneProfile].self, from: data),
              let profile = profiles.first else { return }

        displayName = profile.display_name
        carbyneUsername = profile.username
        let latestAvatar: URL? = {
            guard let path = profile.avatar_path, !path.isEmpty else { return nil }
            let encodedPath = path.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
            return URL(string: projectURL.absoluteString + "/storage/v1/object/public/avatars/" + encodedPath)
        }()
        guard latestAvatar != credentials.avatarURL else { return }
        save(Credentials(
            accessToken: credentials.accessToken,
            refreshToken: credentials.refreshToken,
            expiresAt: credentials.expiresAt,
            email: credentials.email,
            userID: credentials.userID,
            avatarURL: latestAvatar
        ))
    }

    private func fetchCarbyneAvatar(userID: String?, accessToken: String) async -> URL? {
        guard let userID,
              var components = URLComponents(url: projectURL.appendingPathComponent("rest/v1/profiles"), resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = [URLQueryItem(name: "select", value: "avatar_path"), URLQueryItem(name: "id", value: "eq." + userID)]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer " + accessToken, forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let profiles = try? JSONDecoder().decode([CarbyneProfile].self, from: data),
              let path = profiles.first?.avatar_path, !path.isEmpty else { return nil }
        let encodedPath = path.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        return URL(string: projectURL.absoluteString + "/storage/v1/object/public/avatars/" + encodedPath)
    }

    private func save(_ credentials: Credentials) {
        if activeAccountID != credentials.identityKey {
            displayName = nil
            carbyneUsername = nil
        }
        writeKeychainData(try? JSONEncoder().encode(credentials), account: keychainAccount)
        var accounts = loadSavedAccounts()
        accounts.removeAll { $0.identityKey == credentials.identityKey }
        accounts.append(credentials)
        writeKeychainData(try? JSONEncoder().encode(accounts), account: accountsKeychainAccount)
        savedAccounts = accounts.map(makeSavedAccount)

        email = credentials.email
        avatarURL = credentials.avatarURL
        activeAccountID = credentials.identityKey
        isSignedIn = true
    }

    private func clearActiveSession() {
        deleteKeychainItem(account: keychainAccount)
        email = nil
        avatarURL = nil
        displayName = nil
        carbyneUsername = nil
        activeAccountID = nil
        isSignedIn = false
        savedAccounts = loadSavedAccounts().map(makeSavedAccount)
    }

    private func removeSavedAccount(_ accountID: String) {
        var accounts = loadSavedAccounts()
        accounts.removeAll { $0.identityKey == accountID }
        writeKeychainData(try? JSONEncoder().encode(accounts), account: accountsKeychainAccount)
        savedAccounts = accounts.map(makeSavedAccount)
    }

    private func makeSavedAccount(_ credentials: Credentials) -> SavedAccount {
        SavedAccount(id: credentials.identityKey, email: credentials.email, avatarURL: credentials.avatarURL)
    }

    private func loadActiveSession() -> Credentials? {
        guard let data = readKeychainData(account: keychainAccount) else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    private func loadSavedAccounts() -> [Credentials] {
        guard let data = readKeychainData(account: accountsKeychainAccount) else { return [] }
        return (try? JSONDecoder().decode([Credentials].self, from: data)) ?? []
    }

    private func writeKeychainData(_ data: Data?, account: String) {
        guard let data else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(insert as CFDictionary, nil)
    }

    private func readKeychainData(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return data
    }

    private func deleteKeychainItem(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

struct AuthFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
