import Foundation

/// OAuth2/OIDC settings for the public client (authorization code + PKCE).
/// All values come from the build configuration (`AppConfig`).
enum OAuthConfig {
    static let clientID = AppConfig.oauthClientID
    static let callbackScheme = AppConfig.urlScheme
    static let redirectURI = "\(AppConfig.urlScheme)://oauth"
    static let scopes = "openid profile email offline_access"

    static let ssoHost = AppConfig.authHost
    static let issuer = endpoint("application/o/\(AppConfig.oauthIssuerSlug)/")
    static let authorizeURL = endpoint("application/o/authorize/")
    static let tokenURL = endpoint("application/o/token/")
    static let revokeURL = endpoint("application/o/revoke/")
    static let endSessionURL = endpoint("application/o/\(AppConfig.oauthIssuerSlug)/end-session/")

    private static func endpoint(_ path: String) -> URL {
        URL(string: AppConfig.authBaseURL.absoluteString + "/" + path)!
    }
}
