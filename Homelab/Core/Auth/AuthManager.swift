import AuthenticationServices
import Foundation
import Observation
import UIKit

/// Ingelogde gebruiker, uit de claims van het id_token.
struct AuthUser: Equatable, Codable {
    var username: String
    var name: String?
    var email: String?

    /// Naam voor in de UI: volledige naam, anders gebruikersnaam.
    var displayName: String { (name?.isEmpty == false ? name : nil) ?? username }

    /// Maximaal twee initialen ("Sam de Vries" → "SV").
    var initials: String {
        let words = displayName.split(separator: " ")
        let letters = [words.first?.first, words.count > 1 ? words.last?.first : nil].compactMap { $0 }
        return String(letters).uppercased()
    }
}

/// Tokens zoals ze in de Keychain staan.
struct TokenSet: Codable {
    var accessToken: String
    var refreshToken: String?
    var idToken: String?
    var expiresAt: Date
}

/// Login bij de SSO-provider (OAuth2 Authorization Code + PKCE), tokens in de Keychain,
/// automatisch verversen (single-flight) en uitloggen.
///
/// Gebruik in views: `@Environment(AuthManager.self) private var auth`.
/// Netwerkcode gebruikt `APIClient`; die vraagt tokens hier op.
@Observable
@MainActor
final class AuthManager {
    enum State: Equatable {
        case signedOut
        case signedIn
    }

    static let shared = AuthManager()

    /// `.signedIn` zolang er tokens zijn. Wordt `.signedOut` na uitloggen of als verversen definitief mislukt.
    private(set) var state: State = .signedOut
    /// Ingelogde gebruiker (uit het id_token), `nil` als uitgelogd.
    private(set) var user: AuthUser?
    /// `true` terwijl de SSO-loginpagina open is of de code wordt ingewisseld.
    private(set) var isSigningIn = false
    /// Nederlandse foutmelding voor het loginscherm (bijv. "Je sessie is verlopen").
    var errorMessage: String?

    @ObservationIgnored private var tokens: TokenSet?
    @ObservationIgnored private var refreshTask: Task<String, Error>?
    @ObservationIgnored private var webSession: ASWebAuthenticationSession?
    @ObservationIgnored private var anchor: WebAuthAnchor?
    @ObservationIgnored private let http = URLSession(configuration: .ephemeral)

    private static let keychainKey = "oauth.tokens"

    init() {
        if DemoMode.isEnabled {
            if !DemoMode.startsSignedOut {
                user = DemoMode.user
                state = .signedIn
            }
            return
        }
        if let data = Keychain.data(for: Self.keychainKey),
           let saved = try? JSONDecoder().decode(TokenSet.self, from: data) {
            tokens = saved
            user = Self.user(fromIDToken: saved.idToken)
            state = .signedIn
        }
    }

    // MARK: - Inloggen

    /// Opent de SSO-login (gedeelde Safari-sessie, dus passkeys/bestaande sessie werken)
    /// en wisselt de code in voor tokens. Fouten komen in `errorMessage`; annuleren is stil.
    func signIn() async {
        guard !isSigningIn else { return }
        if DemoMode.isEnabled {
            user = DemoMode.user
            state = .signedIn
            return
        }
        isSigningIn = true
        errorMessage = nil
        defer { isSigningIn = false }

        let pkce = PKCE()
        let stateParam = PKCE.randomURLSafe(byteCount: 16)
        var comps = URLComponents(url: OAuthConfig.authorizeURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: OAuthConfig.clientID),
            .init(name: "redirect_uri", value: OAuthConfig.redirectURI),
            .init(name: "scope", value: OAuthConfig.scopes),
            .init(name: "state", value: stateParam),
            .init(name: "code_challenge", value: pkce.challenge),
            .init(name: "code_challenge_method", value: "S256"),
        ]

        do {
            let callback = try await presentWebLogin(url: comps.url!)
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func item(_ n: String) -> String? { items.first { $0.name == n }?.value }
            if let err = item("error") {
                throw AuthError.message(item("error_description") ?? "\(AppConfig.ssoName) weigerde de login (\(err)).")
            }
            guard item("state") == stateParam, let code = item("code") else {
                throw AuthError.message("Ongeldig antwoord van \(AppConfig.ssoName). Probeer het opnieuw.")
            }
            let new = try await tokenRequest([
                "grant_type": "authorization_code",
                "code": code,
                "redirect_uri": OAuthConfig.redirectURI,
                "client_id": OAuthConfig.clientID,
                "code_verifier": pkce.verifier,
            ])
            store(new)
            state = .signedIn
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // gebruiker tikte op Annuleer
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func presentWebLogin(url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: OAuthConfig.callbackScheme) { url, error in
                if let url { cont.resume(returning: url) }
                else { cont.resume(throwing: error ?? AuthError.message("Inloggen mislukt.")) }
            }
            session.prefersEphemeralWebBrowserSession = false
            let anchor = WebAuthAnchor(window: Self.presentationWindow())
            session.presentationContextProvider = anchor
            self.anchor = anchor
            webSession = session
            if !session.start() {
                cont.resume(throwing: AuthError.message("Kon het loginvenster niet openen."))
            }
        }
    }

    private static func presentationWindow() -> UIWindow {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let key = scenes.flatMap(\.windows).first(where: \.isKeyWindow) { return key }
        if let window = scenes.first?.windows.first { return window }
        return UIWindow(frame: .zero)
    }

    // MARK: - Tokens

    /// Geldig access-token; ververst eerst als het binnen 60 s verloopt.
    /// Gooit `APIError.notAuthenticated` als er niet (meer) ingelogd is.
    func validAccessToken() async throws -> String {
        if DemoMode.isEnabled { return "demo" }
        guard let tokens else { throw APIError.notAuthenticated }
        if tokens.expiresAt > Date().addingTimeInterval(60) { return tokens.accessToken }
        return try await refreshAccessToken(staleToken: tokens.accessToken)
    }

    /// Ververst het access-token. Single-flight: gelijktijdige aanroepen wachten op dezelfde refresh.
    /// Geef `staleToken` mee (het token dat een 401 kreeg); als intussen al een nieuw token is
    /// opgehaald, komt dat direct terug zonder nieuwe refresh.
    /// Bij een definitief geweigerde refresh wordt lokaal uitgelogd (`state = .signedOut`).
    func refreshAccessToken(staleToken: String? = nil) async throws -> String {
        if let staleToken, let tokens, tokens.accessToken != staleToken,
           tokens.expiresAt > Date().addingTimeInterval(30) {
            return tokens.accessToken
        }
        if let refreshTask { return try await refreshTask.value }
        let task = Task { try await self.performRefresh() }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    private func performRefresh() async throws -> String {
        guard let refresh = tokens?.refreshToken else {
            signOutLocally(message: "Je sessie is verlopen. Log opnieuw in.")
            throw APIError.notAuthenticated
        }
        do {
            var new = try await tokenRequest([
                "grant_type": "refresh_token",
                "refresh_token": refresh,
                "client_id": OAuthConfig.clientID,
            ])
            if new.refreshToken == nil { new.refreshToken = refresh }
            if new.idToken == nil { new.idToken = tokens?.idToken }
            store(new)
            return new.accessToken
        } catch AuthError.rejected {
            signOutLocally(message: "Je sessie is verlopen. Log opnieuw in.")
            throw APIError.notAuthenticated
        }
    }

    /// POST naar het token-endpoint. 400/401 → `AuthError.rejected` (refresh-token ongeldig).
    private func tokenRequest(_ form: [String: String]) async throws -> TokenSet {
        var req = URLRequest(url: OAuthConfig.tokenURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = Self.formEncode(form)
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

    private func store(_ new: TokenSet) {
        tokens = new
        if let u = Self.user(fromIDToken: new.idToken) { user = u }
        if let data = try? JSONEncoder().encode(new) { Keychain.set(data, for: Self.keychainKey) }
    }

    // MARK: - Uitloggen

    /// Trekt de tokens in bij de SSO-provider (best effort) en wist ze lokaal.
    /// De SSO-sessie in Safari blijft bestaan, dus opnieuw inloggen gaat snel.
    func signOut() async {
        let old = tokens
        signOutLocally(message: nil)
        if DemoMode.isEnabled { return }
        for (token, hint) in [(old?.refreshToken, "refresh_token"), (old?.accessToken, "access_token")] {
            guard let token else { continue }
            var req = URLRequest(url: OAuthConfig.revokeURL)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Self.formEncode(["token": token, "token_type_hint": hint, "client_id": OAuthConfig.clientID])
            _ = try? await http.data(for: req)
        }
    }

    /// Wist tokens zonder netwerk en toont het loginscherm met `message`.
    func signOutLocally(message: String?) {
        tokens = nil
        user = nil
        if !DemoMode.isEnabled { Keychain.delete(Self.keychainKey) }
        errorMessage = message
        state = .signedOut
    }

    // MARK: - Helpers

    private static func formEncode(_ form: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.map { k, v in
            "\(k)=\(v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)"
        }.joined(separator: "&").data(using: .utf8)!
    }

    static func user(fromIDToken token: String?) -> AuthUser? {
        guard let token else { return nil }
        let parts = token.split(separator: ".")
        guard parts.count >= 2, let data = Data(base64URLEncoded: String(parts[1])),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let username = (claims["preferred_username"] as? String) ?? (claims["sub"] as? String) ?? "?"
        return AuthUser(username: username, name: claims["name"] as? String, email: claims["email"] as? String)
    }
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

/// Levert het venster waarboven de SSO-loginpagina verschijnt.
final class WebAuthAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let window: UIWindow

    init(window: UIWindow) {
        self.window = window
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        window
    }
}
