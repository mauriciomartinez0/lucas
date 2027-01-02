import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What the two apps share. The server gives this app nothing else of the account (ADR-0006 of Bitácora).
public enum LinkTable: String, Sendable, Hashable, Codable, CaseIterable {
    case categories, accounts, recurring, expenses, incomes
}

/// One record as it travels.
public struct SyncChange: Codable, Equatable, Sendable {
    public var table: String
    public var id: String
    public var hlc: String
    public var deleted: Bool
    public var data: JSONValue?
}

struct SyncRequest: Codable, Sendable {
    var app = "lucas"
    var cursor: String?
    var changes: [SyncChange]
}

struct RejectedChange: Codable, Equatable, Sendable {
    var table: String
    var id: String
    var code: String
}

struct SyncResponse: Codable, Sendable {
    var cursor: String?
    var hasMore = false
    var changes: [SyncChange] = []
    var rejected: [RejectedChange]?
}

struct LinkUser: Codable, Equatable, Sendable {
    var id: String
    var email: String
}

struct AuthResponse: Codable, Sendable {
    var accessToken: String
    var refreshToken: String
    /// Seconds the access token lasts.
    var expiresIn: Double
    var user: LinkUser
}

/// An error of the server. `code` comes in the body and is stable; "network" means it was not reached.
public struct LinkError: Error, Equatable, Sendable {
    public let status: Int
    public let code: String
    var isNetwork: Bool { code == "network" }
}

/// The part of Bitácora's API this app uses (docs/SYNC.md of Bitácora). `LinkSession` keeps the tokens.
struct LinkAPI: Sendable {
    /// Sends the request and returns the status and the body. Tests replace it.
    typealias Transport = @Sendable (URLRequest) async throws -> (status: Int, body: Data)

    let baseURL: URL
    let transport: Transport

    init(baseURL: URL, transport: Transport? = nil) {
        self.baseURL = baseURL
        self.transport = transport ?? Self.urlSession()
    }

    /// `app` limits the session to the tables both apps share.
    func login(email: String, password: String) async throws -> AuthResponse {
        try await post("auth/login", ["email": email, "password": password, "device": "Lucas en iPhone", "app": "lucas"])
    }

    func refresh(_ token: String) async throws -> AuthResponse {
        try await post("auth/refresh", ["refreshToken": token])
    }

    func logout(_ token: String) async throws {
        try await send("auth/logout", ["refreshToken": token])
    }

    func sync(_ request: SyncRequest, token: String) async throws -> SyncResponse {
        try await post("sync", request, token: token)
    }

    private func post<Output: Decodable>(
        _ path: String, _ body: some Encodable & Sendable, token: String? = nil
    ) async throws -> Output {
        let data = try await send(path, body, token: token)
        guard let output = try? JSONDecoder().decode(Output.self, from: data) else {
            throw LinkError(status: 200, code: "bad_response")
        }
        return output
    }

    @discardableResult
    private func send(_ path: String, _ body: some Encodable & Sendable, token: String? = nil) async throws -> Data {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, application/problem+json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let status: Int, data: Data
        do { (status, data) = try await transport(request) } catch { throw LinkError(status: 0, code: "network") }
        if (200..<300).contains(status) { return data }
        let code = (try? JSONDecoder().decode(Problem.self, from: data))?.code.flatMap { $0.isEmpty ? nil : $0 }
        throw LinkError(status: status, code: code ?? Self.fallbackCode(status))
    }

    private struct Problem: Decodable { var code: String? }

    private static func fallbackCode(_ status: Int) -> String {
        switch status {
        case 401: "unauthorized"
        case 413: "payload_too_large"
        case 429: "rate_limited"
        case 500...: "server_error"
        default: "bad_request"
        }
    }

    /// Nothing is cached on disk: the answers carry tokens and movements.
    private static func urlSession() -> Transport {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        let session = URLSession(configuration: configuration)
        return { request in
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (http.statusCode, data)
        }
    }
}
