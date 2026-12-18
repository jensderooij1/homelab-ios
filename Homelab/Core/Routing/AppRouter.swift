import Foundation
import Observation

/// Subpagina's van Instellingen (`Features/Settings`).
enum SettingsRoute: Hashable {
    case claudeAccount, marktspeurSearch, marktspeurMail, marktspeurNotify
    case inviteMail
    case widgets
}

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

    /// Doel binnen een tab (uit een widget-link). De tab handelt hem af en zet hem op `nil`.
    var pendingLink: DeepLink?

    /// Instellingen-sheet (één voor de hele app, geopend via de avatar rechtsboven op elke tab).
    /// `MainTabView` toont hem; tabs herladen hun gegevens als hij weer dicht gaat.
    var settingsPresented = false
    /// Subpagina die bij het openen meteen wordt getoond (deep link, bijv. vanuit een waarschuwing).
    var settingsRoute: SettingsRoute?

    /// Opent Instellingen, optioneel meteen op een subpagina.
    func openSettings(_ route: SettingsRoute? = nil) {
        settingsRoute = route
        settingsPresented = true
    }

    enum DeepLink: Equatable {
        case host(String)
        case search(Int)
        case upload(Int)
    }

    /// Verwerkt `onOpenURL`: bestanden → `pendingUpload` + Actual-tab;
    /// `<url-scheme>://<tab>` → die tab; widget-links `<scheme>://servers/host/<naam>`,
    /// `<scheme>://marktspeur/search/<id>`, `<scheme>://actual/upload/<id>` → tab + `pendingLink`.
    /// OAuth-callbacks worden genegeerd
    /// (die handelt `ASWebAuthenticationSession` zelf af).
    func handleOpenURL(_ url: URL) {
        if url.isFileURL {
            pendingUpload = Self.copyToTemp(url) ?? url
            selectedTab = .actual
            return
        }
        guard url.scheme == OAuthConfig.callbackScheme, let host = url.host(), host != "oauth" else { return }
        guard let tab = AppTab(rawValue: host.lowercased()) else { return }
        selectedTab = tab
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 2 else { return }
        switch (tab, parts[0]) {
        case (.servers, "host"): pendingLink = .host(parts[1])
        case (.marktspeur, "search"): pendingLink = Int(parts[1]).map(DeepLink.search)
        case (.actual, "upload"): pendingLink = Int(parts[1]).map(DeepLink.upload)
        default: break
        }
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
