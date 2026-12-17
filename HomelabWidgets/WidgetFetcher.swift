import Foundation

enum WidgetFetchError: Error {
    /// Geen tokens, of de SSO-provider weigert het refresh-token: de app moet opnieuw inloggen.
    case needsLogin
}

/// Netwerk voor de widget-extensie: zelfde backend en tokens als de app (gedeelde Keychain),
/// maar zonder UI en zonder ooit uit te loggen. Verversen gaat via `TokenStore.refresh`
/// (slot tussen app en widget).
enum WidgetFetcher {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        return URLSession(configuration: config, delegate: WidgetNoRedirect(), delegateQueue: nil)
    }()

    static func json(_ path: String) async throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: try await data(path))
    }

    static func data(_ path: String) async throws -> Data {
        guard var tokens = TokenStore.load() else { throw WidgetFetchError.needsLogin }
        if tokens.expiresAt <= Date().addingTimeInterval(60) { tokens = try await refresh(tokens) }
        var (data, resp) = try await get(path, token: tokens.accessToken)
        if TokenStore.isAuthFailure(resp) {
            tokens = try await refresh(tokens)
            (data, resp) = try await get(path, token: tokens.accessToken)
            if TokenStore.isAuthFailure(resp) { throw WidgetFetchError.needsLogin }
        }
        guard (200..<300).contains(resp.statusCode) else {
            throw APIError.http(status: resp.statusCode, detail: nil)
        }
        return data
    }

    private static func refresh(_ tokens: TokenSet) async throws -> TokenSet {
        do {
            return try await TokenStore.refresh(current: tokens)
        } catch AuthError.rejected {
            throw WidgetFetchError.needsLogin
        }
    }

    private static func get(_ path: String, token: String) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: path, relativeTo: AppConfig.baseURL)?.absoluteURL else { throw APIError.invalidURL(path) }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("homelab", forHTTPHeaderField: "X-Requested-With")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw APIError.network(URLError(.badServerResponse)) }
            return (data, http)
        } catch let e as URLError {
            throw APIError.network(e)
        }
    }

    static func freshness(for error: Error) -> WidgetFreshness {
        if case WidgetFetchError.needsLogin = error { return .needsLogin }
        return .cached
    }
}

private final class WidgetNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}

/// Haalt per widget de gegevens op; valt bij een fout terug op de bewaarde momentopname.
/// Is de momentopname jonger dan 5 minuten (net door de app geschreven), dan geen netwerk.
enum WidgetLoader {
    static let freshWindow: TimeInterval = 5 * 60

    private static func isFresh(_ date: Date?) -> Bool {
        guard let date else { return false }
        return Date().timeIntervalSince(date) < freshWindow
    }

    static func servers() async -> (ServersSnapshot?, WidgetFreshness) {
        let cached = SnapshotStore.servers
        if let cached, isFresh(cached.updatedAt) { return (cached, .live) }
        do {
            async let overview = WidgetFetcher.json("/api/fleet/overview")
            async let runs = try? WidgetFetcher.json("/api/fleet/runs?limit=5")
            let names = await hostNames()
            let snap = WidgetDataBuilder.servers(overview: try await overview, runs: await runs, names: names)
            SnapshotStore.save(snap, "servers")
            return (snap, .live)
        } catch {
            return (cached, WidgetFetcher.freshness(for: error))
        }
    }

    /// Nette servernamen; hooguit twee keer per dag opnieuw ophalen.
    private static func hostNames() async -> WidgetDataBuilder.HostNames {
        let name = "fleet-names"
        let file = SharedEnvironment.sharedDirectory.appendingPathComponent("\(name).json")
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if modified == nil || Date().timeIntervalSince(modified!) > 12 * 3600,
           let data = try? await WidgetFetcher.data("/static/fleet/names.json") {
            SnapshotStore.saveRaw(data, name)
            return .init(data: data)
        }
        return .init(data: SnapshotStore.loadRaw(name))
    }

    static func marktspeur(searchID: Int?) async -> (MarktspeurSnapshot?, WidgetFreshness) {
        let cached = SnapshotStore.marktspeur
        if let cached, isFresh(cached.updatedAt), let s = cached.search(searchID), s.items.count > 1 || s.items.isEmpty {
            return (cached, .live)
        }
        do {
            let list = try await WidgetFetcher.json("/api/searches")
            var snap = WidgetDataBuilder.marktspeur(list: list, previous: cached)
            if let chosen = snap.search(searchID),
               let detail = try? await WidgetFetcher.json("/api/searches/\(chosen.id)"),
               let merged = WidgetDataBuilder.merging(detail: detail, into: snap) {
                snap = merged
            }
            SnapshotStore.save(snap, "marktspeur")
            return (snap, .live)
        } catch {
            return (cached, WidgetFetcher.freshness(for: error))
        }
    }

    static func actual() async -> (ActualSnapshot?, WidgetFreshness) {
        let cached = SnapshotStore.actual
        // Tijdens een import niet op de cache vertrouwen.
        if let cached, isFresh(cached.updatedAt), cached.latest?.isBusy != true { return (cached, .live) }
        do {
            let snap = WidgetDataBuilder.actual(uploads: try await WidgetFetcher.json("/api/fleet/uploads"))
            SnapshotStore.save(snap, "actual")
            return (snap, .live)
        } catch {
            return (cached, WidgetFetcher.freshness(for: error))
        }
    }

    /// Entries om de 10 minuten (zodat "bijgewerkt … geleden" en "vandaag/morgen" kloppen),
    /// nieuwe timeline na 30 minuten (na een uur als er ingelogd moet worden).
    static func timeline<E>(_ make: (Date) -> E, freshness: WidgetFreshness) -> ([E], Date) {
        let now = Date()
        let entries = (0..<3).map { make(now.addingTimeInterval(Double($0) * 600)) }
        let next = now.addingTimeInterval(freshness == .needsLogin ? 3600 : 1800)
        return (entries, next)
    }
}
