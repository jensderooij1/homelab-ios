import Foundation

/// Build-time configuration. Values come from `Config/Private.xcconfig` (not in git; CI writes it
/// from a secret) and reach the app through Info.plist keys (`HL…`, see project.yml).
/// See `Config/Private.example.xcconfig` for the keys.
enum AppConfig {
    /// Backend for `/api/*` and `/static/*`.
    static let baseURL: URL = url("HLBaseURL")
    /// Web version, opened from the account sheet.
    static let webURL: URL = optionalURL("HLWebURL") ?? baseURL
    /// Base of the OIDC provider (scheme + host).
    static let authBaseURL: URL = url("HLAuthBaseURL")
    static let oauthClientID: String = required("HLOAuthClientID")
    static let oauthIssuerSlug: String = required("HLOAuthIssuerSlug")
    /// Custom URL scheme: OAuth redirect (`<scheme>://oauth`) and deep links (`<scheme>://<tab>`).
    static let urlScheme: String = required("HLURLScheme")
    /// Name of the login provider in UI text ("Inloggen met …").
    static let ssoName: String = optional("HLSSOName") ?? "SSO"
    /// `X-Requested-With` value the fleet API (`/api/fleet/*`) expects on POST.
    static let fleetCSRF: String = optional("HLFleetCSRF") ?? "homelab"
    /// Banks offered when the server can't detect one: `id:Name,id:Name`.
    static let banks: [(id: String, name: String)] = (optional("HLBanks") ?? "")
        .split(separator: ",")
        .compactMap { item in
            let parts = item.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
            return (id: parts[0], name: parts[1])
        }

    /// Host of the OIDC provider (to recognise login redirects).
    static var authHost: String { authBaseURL.host ?? "" }

    // MARK: - Info.plist

    private static func optional(_ key: String) -> String? {
        guard let v = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
        // Unresolved `$(VAR)` = the setting is missing from Private.xcconfig.
        return t.isEmpty || t.hasPrefix("$(") ? nil : t
    }

    private static func required(_ key: String) -> String {
        guard let v = optional(key) else {
            fatalError("Info.plist key \(key) is missing: create Config/Private.xcconfig (see Private.example.xcconfig)")
        }
        return v
    }

    private static func optionalURL(_ key: String) -> URL? {
        optional(key).flatMap { URL(string: $0.hasSuffix("/") ? String($0.dropLast()) : $0) }
    }

    private static func url(_ key: String) -> URL {
        guard let u = optionalURL(key) else {
            fatalError("Info.plist key \(key) is not a valid URL (see Config/Private.example.xcconfig)")
        }
        return u
    }
}
