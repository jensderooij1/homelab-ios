import Foundation
import Observation

/// HTTP-client voor de Homelab-backend (`AppConfig.baseURL`).
///
/// - Stuurt altijd `Authorization: Bearer <token>`, `X-Requested-With: homelab` (CSRF-check
///   van de backend) en `Accept: application/json`.
/// - Volgt geen redirects. Een 401 of een redirect naar de SSO-login betekent "token ongeldig":
///   er wordt één keer ververst en opnieuw geprobeerd; lukt dat niet, dan wordt uitgelogd.
/// - Geen globale key-strategie: gebruik expliciete `CodingKeys` (backend = snake_case) of geef
///   een eigen `decoder:` mee. Datums: zie `DateParsing`.
///
/// Gebruik in views: `@Environment(APIClient.self) private var api`.
@Observable
@MainActor
final class APIClient {
    static let shared = APIClient(auth: .shared)

    let baseURL: URL
    @ObservationIgnored private let auth: AuthManager
    @ObservationIgnored private let session: URLSession

    init(baseURL: URL = AppConfig.baseURL, auth: AuthManager) {
        self.baseURL = baseURL
        self.auth = auth
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        session = URLSession(configuration: config, delegate: NoRedirectDelegate(), delegateQueue: nil)
    }

    // MARK: - Getypeerde helpers

    /// GET en decodeer JSON naar `T`.
    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [],
                           decoder: JSONDecoder = JSONDecoder()) async throws -> T {
        let (data, _) = try await fetch(.get, path, query: query)
        return try decode(data, decoder: decoder)
    }

    /// GET als losse JSON (`JSONValue`).
    func getJSON(_ path: String, query: [URLQueryItem] = []) async throws -> JSONValue {
        try await get(path, query: query)
    }

    /// Request met JSON-body (of `nil`) en JSON-antwoord.
    func send<T: Decodable, B: Encodable>(_ method: HTTPMethod, _ path: String, body: B?,
                                          query: [URLQueryItem] = [],
                                          encoder: JSONEncoder = JSONEncoder(),
                                          decoder: JSONDecoder = JSONDecoder()) async throws -> T {
        let payload = try body.map { try encoder.encode($0) }
        let (data, _) = try await fetch(method, path, query: query, body: payload,
                                       contentType: payload == nil ? nil : "application/json")
        return try decode(data, decoder: decoder)
    }

    /// Request zonder body, met JSON-antwoord.
    func send<T: Decodable>(_ method: HTTPMethod, _ path: String, query: [URLQueryItem] = [],
                            decoder: JSONDecoder = JSONDecoder()) async throws -> T {
        try await send(method, path, body: Optional<NoBody>.none, query: query, decoder: decoder)
    }

    /// Request waarvan het antwoord niet interesseert (alleen succes/fout).
    func perform<B: Encodable>(_ method: HTTPMethod, _ path: String, body: B?,
                               query: [URLQueryItem] = [], encoder: JSONEncoder = JSONEncoder()) async throws {
        let payload = try body.map { try encoder.encode($0) }
        _ = try await fetch(method, path, query: query, body: payload,
                           contentType: payload == nil ? nil : "application/json")
    }

    /// Request zonder body waarvan het antwoord niet interesseert.
    func perform(_ method: HTTPMethod, _ path: String, query: [URLQueryItem] = []) async throws {
        _ = try await fetch(method, path, query: query)
    }

    /// Multipart-upload (`multipart/form-data`) van één bestand plus extra tekstvelden.
    func upload<T: Decodable>(_ path: String, data fileData: Data, filename: String, mimeType: String,
                              fieldName: String = "file", extraFields: [String: String] = [:],
                              decoder: JSONDecoder = JSONDecoder()) async throws -> T {
        let boundary = "homelab-\(UUID().uuidString)"
        var body = Data()
        func add(_ s: String) { body.append(Data(s.utf8)) }
        for (k, v) in extraFields.sorted(by: { $0.key < $1.key }) {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n")
        }
        let safeName = filename.replacingOccurrences(of: "\"", with: "")
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(safeName)\"\r\n")
        add("Content-Type: \(mimeType)\r\n\r\n")
        body.append(fileData)
        add("\r\n--\(boundary)--\r\n")
        let (data, _) = try await fetch(.post, path, body: body,
                                       contentType: "multipart/form-data; boundary=\(boundary)")
        return try decode(data, decoder: decoder)
    }

    // MARK: - Lagere niveaus

    /// Als `raw`, maar gooit `APIError.http` bij een niet-2xx-status.
    func fetch(_ method: HTTPMethod, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
              contentType: String? = nil, headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        let (data, resp) = try await raw(method, path, query: query, body: body, contentType: contentType, headers: headers)
        guard (200..<300).contains(resp.statusCode) else {
            throw APIError.http(status: resp.statusCode, detail: APIError.detail(from: data))
        }
        return (data, resp)
    }

    /// Ruwe request: geeft elke HTTP-status terug (behalve auth-fouten, die worden afgehandeld).
    /// Gooit `APIError.notAuthenticated`, `APIError.network` of `CancellationError`.
    /// `path` is relatief aan `baseURL` (bijv. `/api/searches?x=1`) of een volledige URL op dezelfde host.
    func raw(_ method: HTTPMethod = .get, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
             contentType: String? = nil, headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        let request = try makeRequest(method, path, query: query, body: body, contentType: contentType, headers: headers)
        if DemoMode.isEnabled { return DemoServer.respond(to: request) }
        let token = try await auth.validAccessToken()
        let first = try await execute(request, token: token)
        guard Self.isAuthFailure(first.1) else { return first }

        let fresh = try await auth.refreshAccessToken(staleToken: token)
        let second = try await execute(request, token: fresh)
        if Self.isAuthFailure(second.1) {
            auth.signOutLocally(message: "Geen toegang met deze login. Log opnieuw in.")
            throw APIError.notAuthenticated
        }
        return second
    }

    // MARK: - Intern

    private func makeRequest(_ method: HTTPMethod, _ path: String, query: [URLQueryItem], body: Data?,
                             contentType: String?, headers: [String: String]) throws -> URLRequest {
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL,
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidURL(path)
        }
        if !query.isEmpty { comps.queryItems = (comps.queryItems ?? []) + query }
        guard let final = comps.url else { throw APIError.invalidURL(path) }
        var req = URLRequest(url: final)
        req.httpMethod = method.rawValue
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("homelab", forHTTPHeaderField: "X-Requested-With")
        if let contentType { req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        return req
    }

    private func execute(_ request: URLRequest, token: String) async throws -> (Data, HTTPURLResponse) {
        var req = request
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw APIError.network(URLError(.badServerResponse)) }
            return (data, http)
        } catch let e as URLError {
            if e.code == .cancelled { throw CancellationError() }
            throw APIError.network(e)
        }
    }

    /// 401, of een redirect (3xx) naar de SSO-login (andere host of forward-auth-outpost) = niet ingelogd.
    static func isAuthFailure(_ resp: HTTPURLResponse) -> Bool {
        if resp.statusCode == 401 { return true }
        if (300..<400).contains(resp.statusCode) {
            let location = resp.value(forHTTPHeaderField: "Location") ?? ""
            return (!OAuthConfig.ssoHost.isEmpty && location.contains(OAuthConfig.ssoHost)) || location.contains("/outpost.")
        }
        return false
    }

    private func decode<T: Decodable>(_ data: Data, decoder: JSONDecoder) throws -> T {
        if T.self == EmptyResponse.self, data.isEmpty || data == Data("null".utf8) {
            return EmptyResponse() as! T
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch let DecodingError.keyNotFound(key, ctx) {
            throw APIError.decoding("veld '\(key.stringValue)' ontbreekt (\(Self.path(ctx)))")
        } catch let DecodingError.typeMismatch(_, ctx) {
            throw APIError.decoding("verkeerd type bij \(Self.path(ctx))")
        } catch let DecodingError.valueNotFound(_, ctx) {
            throw APIError.decoding("lege waarde bij \(Self.path(ctx))")
        } catch {
            throw APIError.decoding(error.localizedDescription)
        }
    }

    private static func path(_ ctx: DecodingError.Context) -> String {
        let p = ctx.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
        return p.isEmpty ? "root" : p
    }
}

/// Volgt geen redirects, zodat een SSO-loginredirect als 302 zichtbaar wordt.
private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}
