import Foundation
#if canImport(Security)
import Security
#endif

/// The session ended and could not be renewed: the user has to sign in again. Nothing stored changes.
struct SessionExpiredError: Error {}

/// Where the session is kept: never in the store or in backups.
@MainActor
protocol SecretStore {
    /// `nil` when there is nothing. Throws when it can't be read, for example before the first unlock.
    func read() throws -> Data?
    /// `nil` removes it.
    func write(_ data: Data?) throws
}

/// For tests and Linux.
final class MemorySecrets: SecretStore {
    var data: Data?
    init(_ data: Data? = nil) { self.data = data }
    func read() throws -> Data? { data }
    func write(_ data: Data?) throws { self.data = data }
}

#if canImport(Security)
struct KeychainSecrets: SecretStore {
    struct Failure: Error { let status: OSStatus }

    private var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.mauromm.pulso.bitacora",
            kSecAttrAccount as String: "session",
        ]
    }

    func read() throws -> Data? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        case let status: throw Failure(status: status)
        }
    }

    func write(_ data: Data?) throws {
        guard let data else {
            let status = SecItemDelete(item as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
            return
        }
        let values: [String: Any] = [
            kSecValueData as String: data,
            // Stays on this iPhone: not in iCloud, nor in a backup restored on another one.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(item as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(item.merging(values) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }
}
#endif

@MainActor
func defaultSecrets() -> any SecretStore {
    #if canImport(Security)
    KeychainSecrets()
    #else
    MemorySecrets()
    #endif
}

/// The saved session and the renewal of its access token.
///
/// Each refresh token works once, and using it twice closes the session. So everyone who needs a new token waits for
/// the same renewal, and the new one is saved before it is used.
@MainActor
final class LinkSession {
    struct Saved: Codable, Equatable, Sendable {
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
        var user: LinkUser
        /// The server no longer accepts it.
        var isExpired = false

        init(_ response: AuthResponse) {
            accessToken = response.accessToken
            refreshToken = response.refreshToken
            expiresAt = Date(timeIntervalSinceNow: response.expiresIn)
            user = response.user
        }
    }

    private(set) var current: Saved?
    private let api: LinkAPI
    private let secrets: any SecretStore
    private var isLoaded = false
    /// Could not be saved; tried again before the next use.
    private var isUnsaved = false
    private var renewal: (token: String, task: Task<Saved, any Error>)?

    init(api: LinkAPI, secrets: any SecretStore) {
        self.api = api
        self.secrets = secrets
        load()
    }

    /// If the iPhone has not been unlocked yet, the next call tries again.
    func load() {
        guard !isLoaded else { return }
        do {
            current = try secrets.read().flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
            isLoaded = true
        } catch {}
    }

    func signIn(email: String, password: String) async throws {
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let saved = Saved(try await api.login(email: email, password: password))
        do { try secrets.write(JSONEncoder().encode(saved)) } catch {
            try? await api.logout(saved.refreshToken)
            throw error
        }
        current = saved
        isLoaded = true
        isUnsaved = false
    }

    /// Closes the session on this iPhone. Pass what it returns to `revoke`.
    func close() -> Saved? {
        defer {
            current = nil
            isUnsaved = false
            try? secrets.write(nil)
        }
        return current
    }

    /// Closes it on the server too, if it can be reached.
    func revoke(_ old: Saved?) async {
        if let old, !old.isExpired { try? await api.logout(old.refreshToken) }
    }

    /// Calls with the access token. If the server rejects it, renews it once and repeats.
    func authorized<T: Sendable>(as userID: String, _ call: @Sendable (String) async throws -> T) async throws -> T {
        let first = try await token(as: userID, rejected: nil)
        do { return try await call(first) } catch let error as LinkError where error.status == 401 {}
        let second = try await token(as: userID, rejected: first)
        do { return try await call(second) } catch let error as LinkError where error.status == 401 {
            expire { $0.accessToken == second }
            throw SessionExpiredError()
        }
    }

    private func token(as userID: String, rejected: String?) async throws -> String {
        guard let saved = current, !saved.isExpired, saved.user.id == userID else { throw SessionExpiredError() }
        if isUnsaved { persist() }
        if saved.accessToken != rejected, saved.expiresAt.timeIntervalSinceNow > 30 { return saved.accessToken }
        if let renewal, renewal.token == saved.refreshToken { return try await renewal.task.value.accessToken }
        // In its own task: if whoever asked is cancelled, the new token is still saved.
        let task = Task { try await self.renew(saved) }
        renewal = (saved.refreshToken, task)
        return try await task.value.accessToken
    }

    private func renew(_ old: Saved) async throws -> Saved {
        defer { if renewal?.token == old.refreshToken { renewal = nil } }
        let new: Saved
        do {
            new = Saved(try await stayingAwake { [api] in try await api.refresh(old.refreshToken) })
        } catch let error as LinkError where error.status == 401 {
            expire { $0.refreshToken == old.refreshToken }
            throw SessionExpiredError()
        }
        guard current?.refreshToken == old.refreshToken else {
            // Signed out meanwhile: the new token must not stay open either.
            try? await api.logout(new.refreshToken)
            throw SessionExpiredError()
        }
        current = new
        persist()
        return new
    }

    private func persist() {
        do {
            try secrets.write(current.map { try JSONEncoder().encode($0) })
            isUnsaved = false
        } catch {
            isUnsaved = true
        }
    }

    private func expire(if matches: (Saved) -> Bool) {
        guard var saved = current, matches(saved) else { return }
        saved.isExpired = true
        saved.accessToken = ""
        saved.refreshToken = ""
        current = saved
        persist()
    }
}

/// Asks iOS for a few more seconds if the app goes to the background during `work`. A renewal cut halfway spends the
/// old token on the server and leaves the iPhone without the new one.
func stayingAwake<T: Sendable>(_ work: @Sendable () async throws -> T) async rethrows -> T {
    #if os(iOS)
    let done = DispatchSemaphore(value: 0)
    ProcessInfo.processInfo.performExpiringActivity(withReason: "Bitácora") { expired in
        if expired { done.signal() } else { done.wait() }
    }
    defer { done.signal() }
    #endif
    return try await work()
}
