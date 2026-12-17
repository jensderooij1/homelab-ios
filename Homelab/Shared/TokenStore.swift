import Foundation

/// Tokens zoals ze in de Keychain staan.
struct TokenSet: Codable, Equatable {
    var accessToken: String
    var refreshToken: String?
    var idToken: String?
    var expiresAt: Date
}

enum AuthError: LocalizedError {
    case rejected
    case message(String)

    var errorDescription: String? {
        switch self {
        case .rejected: "\(AppConfig.ssoName) weigerde de inloggegevens. Log opnieuw in."
        case .message(let m): m
        }
    }
}

/// Tokenopslag en -verversing die veilig is tussen processen (app + widget).
///
/// - Tokens staan als JSON in de gedeelde Keychain (`Keychain`, sleutel `oauth.tokens`).
/// - Verversen gebeurt onder een bestandsslot (`CrossProcessLock`) en leest vlak ervoor de nieuwste
///   tokens uit de Keychain: heeft het andere proces net ververst, dan worden die tokens gebruikt
///   (refresh-tokens zijn eenmalig bij de SSO-provider, dus nooit twee keer hetzelfde token inwisselen).
/// - Wordt het refresh-token geweigerd, dan wordt eerst nog gekeken of de Keychain intussen nieuwere
///   tokens heeft; pas daarna `AuthError.rejected`. Uitloggen (wissen) doet alleen de app.
enum TokenStore {
    static let keychainKey = "oauth.tokens"
    private static let http = URLSession(configuration: .ephemeral)

    static func load() -> TokenSet? {
        guard let data = Keychain.data(for: keychainKey) else { return nil }
        return try? JSONDecoder().decode(TokenSet.self, from: data)
    }

    static func save(_ tokens: TokenSet) {
        if let data = try? JSONEncoder().encode(tokens) { Keychain.set(data, for: keychainKey) }
    }

    static func delete() {
        Keychain.delete(keychainKey)
    }

    /// Nieuwe tokens op basis van `current` (de tokens die de aanroeper nu heeft).
    static func refresh(current: TokenSet?) async throws -> TokenSet {
        let lock = await CrossProcessLock.acquire("token-refresh")
        defer { lock?.release() }

        let latest = load()
        if let latest, latest.accessToken != current?.accessToken,
           latest.expiresAt > Date().addingTimeInterval(60) {
            return latest // het andere proces heeft net ververst
        }
        let base = latest ?? current
        guard let base, let refresh = base.refreshToken else { throw AuthError.rejected }
        do {
            var new = try await tokenRequest([
                "grant_type": "refresh_token",
                "refresh_token": refresh,
                "client_id": OAuthConfig.clientID,
            ])
            if new.refreshToken == nil { new.refreshToken = refresh }
            if new.idToken == nil { new.idToken = base.idToken }
            save(new)
            return new
        } catch AuthError.rejected {
            if let again = load(), again.refreshToken != refresh, again.expiresAt > Date().addingTimeInterval(30) {
                return again
            }
            throw AuthError.rejected
        }
    }

    /// POST naar het token-endpoint. 400/401 → `AuthError.rejected` (code of refresh-token ongeldig).
    static func tokenRequest(_ form: [String: String]) async throws -> TokenSet {
        var req = URLRequest(url: OAuthConfig.tokenURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = formEncode(form)
        let (data, resp): (Data, URLResponse)
        do { (data, resp) = try await http.data(for: req) }
        catch let e as URLError { throw APIError.network(e) }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 400 || status == 401 { throw AuthError.rejected }
        guard (200..<300).contains(status) else { throw APIError.http(status: status, detail: APIError.detail(from: data)) }
        struct Response: Decodable {
            let access_token: String
            let refresh_token: String?
            let id_token: String?
            let expires_in: Double?
        }
        guard let r = try? JSONDecoder().decode(Response.self, from: data) else {
            throw AuthError.message("Onverwacht antwoord van \(AppConfig.ssoName).")
        }
        return TokenSet(accessToken: r.access_token, refreshToken: r.refresh_token, idToken: r.id_token,
                        expiresAt: Date().addingTimeInterval(r.expires_in ?? 300))
    }

    static func formEncode(_ form: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.map { k, v in
            "\(k)=\(v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)"
        }.joined(separator: "&").data(using: .utf8)!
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
}
