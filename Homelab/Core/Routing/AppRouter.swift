import Foundation
import Observation

/// De vijf tabs, in volgorde.
enum AppTab: String, Hashable, CaseIterable {
    case apps, servers, actual, marktspeur, gebruikers
}

/// App-brede navigatie: geselecteerde tab en binnenkomende bestanden/links.
///
/// Gebruik in views: `@Environment(AppRouter.self) private var router`.
@Observable
@MainActor
final class AppRouter {
    static let shared = AppRouter()

    /// Huidige tab. Zet hem om van tab te wisselen.
    var selectedTab: AppTab = .apps

    /// Bankexport (.xls/.csv) die via "Open in Homelab" binnenkwam, als kopie in de tijdelijke map.
    /// De Actual-tab verwerkt hem en zet hem daarna op `nil`.
    var pendingUpload: URL?

    /// Verwerkt `onOpenURL`: bestanden → `pendingUpload` + Actual-tab;
    /// `<url-scheme>://<tab>` → die tab. OAuth-callbacks worden genegeerd
    /// (die handelt `ASWebAuthenticationSession` zelf af).
    func handleOpenURL(_ url: URL) {
        if url.isFileURL {
            pendingUpload = Self.copyToTemp(url) ?? url
            selectedTab = .actual
            return
        }
        guard url.scheme == OAuthConfig.callbackScheme, let host = url.host(), host != "oauth" else { return }
        if let tab = AppTab(rawValue: host.lowercased()) { selectedTab = tab }
    }

    private static func copyToTemp(_ url: URL) -> URL? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("uploads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
            return dest
        } catch {
            return nil
        }
    }
}
