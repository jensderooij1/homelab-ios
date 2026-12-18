import Foundation
import SwiftUI

/// Demomodus voor screenshots en UI-tests (Visual QA, zie ARCHITECTURE.md).
///
/// Launch-argumenten (of omgevingsvariabele `HOMELAB_DEMO=1`):
/// - `-HomelabDemo`            ingelogd als demogebruiker, `APIClient` serveert fixtures uit `DemoFixtures/` (geen netwerk)
/// - `-HomelabDemoSignedOut`   demomodus, maar op het loginscherm
/// - `-HomelabDemoDark` / `-HomelabDemoLight`  forceert donkere/lichte modus
/// - `-HomelabDemoTab <tab>`   starttab (`apps`, `servers`, `actual`, `marktspeur`, `gebruikers`)
/// - `-HomelabDemoShare`       doet alsof er een bankexport via "Open in Homelab" binnenkwam
///
/// De fixtures zitten alleen in Debug-builds (Release sluit `demo_*` uit). Ze staan versleuteld in git
/// (`Fixtures/demo-fixtures.tar.gz.enc`, zie `scripts/fixtures.sh`).
enum DemoMode {
    private static let args = ProcessInfo.processInfo.arguments

    static let isEnabled: Bool = args.contains("-HomelabDemo") || args.contains("-HomelabDemoSignedOut")
        || ProcessInfo.processInfo.environment["HOMELAB_DEMO"] == "1"
    static let startsSignedOut = args.contains("-HomelabDemoSignedOut")
    static let simulatesShare = isEnabled && args.contains("-HomelabDemoShare")

    static var colorScheme: ColorScheme? {
        guard isEnabled else { return nil }
        if args.contains("-HomelabDemoDark") { return .dark }
        if args.contains("-HomelabDemoLight") { return .light }
        return nil
    }

    static var startTab: AppTab? {
        guard isEnabled, let i = args.firstIndex(of: "-HomelabDemoTab"), i + 1 < args.count else { return nil }
        return AppTab(rawValue: args[i + 1].lowercased())
    }

    static let user = AuthUser(username: "demo", name: "Demo", email: "demo@example.com")

    /// Voorbeeldbestand voor `-HomelabDemoShare`.
    static func sharedFileURL() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bank-export-december.csv")
        let csv = "\"Date\",\"Amount\",\"Counterparty\",\"Description\"\n\"2026-12-14\",\"-12.50\",\"Albert Heijn\",\"Boodschappen\"\n"
        do { try Data(csv.utf8).write(to: url); return url } catch { return nil }
    }
}

/// Nep-backend: koppelt `METHOD /pad?query` aan een fixture via `demo_index.json`.
/// Zoekvolgorde: exact (query gesorteerd) → zonder query → met `*` per padsegment.
/// Onbekende GET → 404; wijzigende requests → `{"ok": true}`.
enum DemoServer {
    private static let index: [String: String] = {
        guard let url = Bundle.main.url(forResource: "demo_index", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return dict
    }()

    static func respond(to request: URLRequest) -> (Data, HTTPURLResponse) {
        let url = request.url ?? URL(string: "https://demo.invalid/")!
        let method = request.httpMethod ?? "GET"
        if method != "GET" {
            return (Data(#"{"ok":true}"#.utf8), response(url, 200))
        }
        if let file = lookup(url), let data = fixture(file) {
            return (data, response(url, 200))
        }
        if let data = imageFixture(url) {
            return (data, response(url, 200, contentType: "image/png"))
        }
        return (Data(#"{"detail":"Demo: geen voorbeelddata voor dit scherm."}"#.utf8), response(url, 404))
    }

    private static func lookup(_ url: URL) -> String? {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let path = comps?.path ?? url.path
        let query = (comps?.queryItems ?? [])
            .map { "\($0.name)=\($0.value ?? "")" }
            .sorted()
            .joined(separator: "&")
        if !query.isEmpty, let f = index["GET \(path)?\(query)"] { return f }
        if let f = index["GET \(path)"] { return f }
        // Wildcards: elk segment afzonderlijk vervangen door *, van achter naar voor
        var segments = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        for i in segments.indices.reversed() where !segments[i].isEmpty {
            let saved = segments[i]
            segments[i] = "*"
            if let f = index["GET " + segments.joined(separator: "/")] { return f }
            segments[i] = saved
        }
        return nil
    }

    private static func fixture(_ file: String) -> Data? {
        let name = (file as NSString).deletingPathExtension
        guard let url = Bundle.main.url(forResource: name, withExtension: "json") else { return nil }
        return try? Data(contentsOf: url)
    }

    /// App icons (`/static/apps/icons/x.png`) → bundled `demo_icon_x.png`;
    /// profile photos (`/api/avatars/<user>`) → bundled `demo_avatar_<user>.png`.
    private static func imageFixture(_ url: URL) -> Data? {
        if url.path.hasPrefix("/api/avatars/") {
            guard let res = Bundle.main.url(forResource: "demo_avatar_" + url.lastPathComponent,
                                            withExtension: "png") else { return nil }
            return try? Data(contentsOf: res)
        }
        guard url.path.hasPrefix("/static/apps/icons/") else { return nil }
        let file = url.lastPathComponent as NSString
        guard let res = Bundle.main.url(forResource: "demo_icon_" + file.deletingPathExtension,
                                        withExtension: file.pathExtension) else { return nil }
        return try? Data(contentsOf: res)
    }

    private static func response(_ url: URL, _ status: Int, contentType: String = "application/json") -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                        headerFields: ["Content-Type": contentType])!
    }
}
