import Foundation
import WidgetKit

/// Brug tussen de app en de widgets: zodra een tab laadt, schrijft de app een momentopname naar de
/// App Group (`SnapshotStore`) en laat hij de betreffende widget opnieuw laden. Herladen gebeurt alleen
/// als de inhoud veranderde (of na 15 min), zodat polling op de Servers-tab de widgets niet blijft verversen.
/// In demomodus wordt niets geschreven.
@MainActor
enum WidgetBridge {
    private static var lastSignature: [String: Int] = [:]
    private static var lastReload: [String: Date] = [:]

    // MARK: - Tabs

    static func servers(overview: Data, runs: Data?) {
        guard !DemoMode.isEnabled, let ov = try? JSONDecoder().decode(JSONValue.self, from: overview) else { return }
        let r = runs.flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }
        let names = WidgetDataBuilder.HostNames(names: FleetNames.shared.names, short: FleetNames.shared.short)
        var snap = WidgetDataBuilder.servers(overview: ov, runs: r, names: names)
        SnapshotStore.save(snap, "servers")
        snap.updatedAt = .distantPast
        reloadIfChanged(WidgetKind.servers, signature: snap.hashValue)
    }

    static func fleetNames(_ data: Data) {
        guard !DemoMode.isEnabled else { return }
        SnapshotStore.saveRaw(data, "fleet-names")
    }

    static func marktspeur(list: JSONValue) {
        guard !DemoMode.isEnabled else { return }
        var snap = WidgetDataBuilder.marktspeur(list: list, previous: SnapshotStore.marktspeur)
        SnapshotStore.save(snap, "marktspeur")
        snap.updatedAt = .distantPast
        reloadIfChanged(WidgetKind.marktspeur, signature: snap.hashValue)
    }

    static func marktspeurDetail(_ detail: JSONValue) {
        guard !DemoMode.isEnabled,
              var snap = WidgetDataBuilder.merging(detail: detail, into: SnapshotStore.marktspeur) else { return }
        SnapshotStore.save(snap, "marktspeur")
        snap.updatedAt = .distantPast
        reloadIfChanged(WidgetKind.marktspeur, signature: snap.hashValue)
    }

    static func actual(uploads: Data) {
        guard !DemoMode.isEnabled, let v = try? JSONDecoder().decode(JSONValue.self, from: uploads) else { return }
        var snap = WidgetDataBuilder.actual(uploads: v)
        SnapshotStore.save(snap, "actual")
        snap.updatedAt = .distantPast
        reloadIfChanged(WidgetKind.actual, signature: snap.hashValue)
    }

    // MARK: - Login

    /// Na inloggen: widgets direct laten ophalen.
    static func signedIn() {
        guard !DemoMode.isEnabled else { return }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Na bewust uitloggen: momentopnames wissen, widgets tonen dan "Open de app om in te loggen".
    static func signedOut() {
        guard !DemoMode.isEnabled else { return }
        for name in ["servers", "marktspeur", "actual"] {
            try? FileManager.default.removeItem(at: SharedEnvironment.sharedDirectory.appendingPathComponent("\(name).json"))
        }
        lastSignature = [:]
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func reloadIfChanged(_ kind: String, signature: Int) {
        let stale = Date().timeIntervalSince(lastReload[kind] ?? .distantPast) > 15 * 60
        guard lastSignature[kind] != signature || stale else { return }
        lastSignature[kind] = signature
        lastReload[kind] = Date()
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }
}
