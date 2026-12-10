import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct ClubUser: Codable, Equatable, Sendable {
    public let id: Int
    public let name: String
    public let role: String
    public let clubId: Int
}

public struct ClubSession: Codable, Equatable, Sendable {
    public let server: URL
    public let user: ClubUser
    public let token: String

    /// Stored with the local Keychain session. Older sessions default to manual Health review.
    public var showsHealthSteps: Bool? = nil
    public var showsHealthWorkoutSuggestions: Bool? = nil

    public var owner: String { "\(server.absoluteString)#\(user.id)" }
}

public enum ClubError: Error, Equatable {
    case invalidServer, invalidResponse, tooLarge, erasedClientID, jumpSessionUnavailable, http(Int)
}

public struct ClubAPI: Sendable {
    public let server: URL
    private static let network: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    public init(server: URL) {
        self.server = server
    }

    public static func serverURL(_ text: String) throws -> URL {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var url = URLComponents(string: cleaned), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil, url.query == nil,
              url.fragment == nil else { throw ClubError.invalidServer }
        url.scheme = "https"
        url.host = host.lowercased()
        while url.percentEncodedPath.hasSuffix("/") { url.percentEncodedPath.removeLast() }
        guard let result = url.url else { throw ClubError.invalidServer }
        return result
    }

    public func login(email: String, password: String) async throws -> ClubSession {
        struct Credentials: Encodable { let email: String; let password: String }
        struct Response: Decodable { let user: ClubUser; let token: String }
        let response: Response = try await request("/api/auth/login", method: "POST",
                                                   body: try JSONEncoder().encode(Credentials(email: email, password: password)))
        guard response.user.id > 0, !response.token.isEmpty else { throw ClubError.invalidResponse }
        return ClubSession(server: server, user: response.user, token: response.token)
    }

    public func todaySnapshot(_ scope: TodaySnapshot.Scope, session: ClubSession) async throws -> TodaySnapshot {
        guard session.server == server,
              TodaySnapshot.Scope(session: session, day: scope.day, language: scope.language) == scope else {
            throw ClubError.invalidResponse
        }
        let data = try await send("/api/me/today", method: "GET", token: session.token, query: [
            URLQueryItem(name: "day", value: scope.day),
            URLQueryItem(name: "language", value: scope.language)
        ])
        return try TodaySnapshot(scope: scope, response: data)
    }

    public func athleteDataExport(session: ClubSession) async throws -> Data {
        guard session.server == server else { throw ClubError.invalidResponse }
        let data = try await send("/api/me/export", method: "GET", token: session.token,
                                  timeout: 120, maxBytes: AthleteDataExport.maxBytes)
        try AthleteDataExport.validate(data, session: session)
        return data
    }

    /// Erases the athlete's data via the session-scoped endpoint, which also revokes the bearer token used for the call.
    /// Expects a strict 204 with an empty body; no fallback to the generic data path.
    public func eraseAthleteData(session: ClubSession) async throws {
        guard session.server == server, session.user.role == "athlete" else { throw ClubError.invalidResponse }
        let data = try await send("/api/me/data/session", method: "DELETE", token: session.token, requiredStatus: 204)
        guard data.isEmpty else { throw ClubError.invalidResponse }
    }

    public func logout(token: String) async throws {
        _ = try await send("/api/auth/logout", method: "POST", token: token)
    }

    public func request<Response: Decodable>(_ path: String, method: String = "GET", token: String? = nil,
                                             query: [URLQueryItem] = [], body: Data? = nil,
                                             timeout: TimeInterval = 30) async throws -> Response {
        let data = try await send(path, method: method, token: token, query: query, body: body, timeout: timeout)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Response.self, from: data)
    }

    func requestWithoutResponse(_ path: String, method: String, token: String) async throws {
        let data = try await send(path, method: method, token: token)
        guard data.isEmpty else { throw ClubError.invalidResponse }
    }

    private func send(_ path: String, method: String, token: String?, query: [URLQueryItem] = [],
                      body: Data? = nil, timeout: TimeInterval = 30,
                      maxBytes: Int = 1_048_576, requiredStatus: Int? = nil) async throws -> Data {
        let validated = try Self.serverURL(server.absoluteString)
        guard var url = URLComponents(url: validated, resolvingAgainstBaseURL: false), path.hasPrefix("/") else {
            throw ClubError.invalidServer
        }
        url.path += path
        if !query.isEmpty { url.queryItems = query }
        guard let endpoint = url.url else { throw ClubError.invalidServer }
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = body
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        // iOS uses streaming to cap the decoded response even when Content-Length is missing.
        #if canImport(FoundationNetworking)
        let (data, response) = try await Self.network.data(for: request)
        let status = try Self.readableStatus(response)
        guard data.count <= maxBytes else { throw ClubError.tooLarge }
        try Self.validate(status: status, body: data)
        if let requiredStatus, status != requiredStatus { throw ClubError.invalidResponse }
        return data
        #else
        let (bytes, response) = try await Self.network.bytes(for: request)
        let status = try Self.readableStatus(response)
        var data = Data()
        for try await byte in bytes {
            guard data.count < maxBytes else { throw ClubError.tooLarge }
            data.append(byte)
        }
        try Self.validate(status: status, body: data)
        if let requiredStatus, status != requiredStatus { throw ClubError.invalidResponse }
        return data
        #endif
    }

    private static func readableStatus(_ response: URLResponse) throws -> Int {
        guard let http = response as? HTTPURLResponse else { throw ClubError.invalidResponse }
        let status = http.statusCode
        guard (200...299).contains(status) || status == 409 || status == 422 else { throw ClubError.http(status) }
        return status
    }

    static func validate(status: Int, body: Data) throws {
        struct ErrorBody: Decodable { let code: String }
        if status == 409 || status == 422 {
            switch (status, (try? JSONDecoder().decode(ErrorBody.self, from: body))?.code) {
            case (409, "erased_client_id"): throw ClubError.erasedClientID
            case (422, "jump_session_unavailable"): throw ClubError.jumpSessionUnavailable
            default: break
            }
        }
        guard (200...299).contains(status) else { throw ClubError.http(status) }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
