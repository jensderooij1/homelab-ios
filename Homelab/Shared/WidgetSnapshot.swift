import Foundation

// Compacte momentopnames voor de widgets. De app schrijft ze naar de App Group zodra een tab
// laadt; de widget haalt ze zelf op (WidgetFetcher) en valt er bij een netwerkfout op terug.

/// Widget-soorten (`kind`), gedeeld door app (herladen) en extensie.
enum WidgetKind {
    static let servers = "HomelabServersWidget"
    static let marktspeur = "HomelabMarktspeurWidget"
    static let actual = "HomelabActualWidget"
}

/// Hoe vers de getoonde gegevens zijn.
enum WidgetFreshness: String, Codable, Hashable {
    /// Net opgehaald (of net door de app geschreven).
    case live
    /// Netwerkfout: bewaarde momentopname.
    case cached
    /// Geen geldige login (verversen geweigerd of geen tokens): bewaarde momentopname + "Open de app".
    case needsLogin
}

// MARK: - Servers

struct ServersSnapshot: Codable, Hashable {
    enum Severity: String, Codable, Hashable { case ok, warn, fail, running, empty }

    struct Problem: Codable, Hashable {
        var host: String
        var name: String
        var type: String
        var text: String
    }

    struct Host: Codable, Hashable {
        var host: String
        var name: String
        var shortName: String
        var pct: Int?
    }

    struct Run: Codable, Hashable {
        var id: Int
        var label: String
        /// ok | problems | running | interrupted | check
        var state: String
        var kind: String?
        var started: Date?
        var detail: String
    }

    struct Running: Codable, Hashable {
        var label: String
        var done: Int
        var total: Int
    }

    var updatedAt: Date
    var hostCount: Int
    var severity: Severity
    var problems: [Problem]
    var running: Running?
    var lastUpdate: Date?
    var lastUpdateSummary: String?
    var nextUpdate: Date?
    /// Voller dan andere eerst.
    var hosts: [Host]
    var warn: Int
    var crit: Int
    var recentRuns: [Run]

    var healthyCount: Int { max(0, hostCount - Set(problems.map(\.host)).count) }

    var title: String {
        switch severity {
        case .running: running.map { "\($0.label) bezig" } ?? "Bezig"
        case .empty: "Nog geen runs"
        case .ok: "Alles in orde"
        case .warn, .fail: problems.count == 1 ? "1 probleem" : "\(problems.count) problemen"
        }
    }

    var subtitle: String {
        switch severity {
        case .running:
            guard let r = running else { return "" }
            return "\(r.done) van \(r.total) servers"
        case .empty: return "\(hostCount) servers"
        case .ok: return "\(hostCount) servers gezond"
        case .warn, .fail:
            if problems.count == 1, let p = problems.first { return "\(p.name): \(p.text)" }
            return "\(healthyCount) van \(hostCount) in orde"
        }
    }

    var symbol: String {
        switch severity {
        case .ok, .empty: "checkmark"
        case .warn: "exclamationmark"
        case .fail: "xmark"
        case .running: "arrow.triangle.2.circlepath"
        }
    }

    func diskLevel(_ pct: Int?) -> Int {
        guard let pct else { return 0 }
        if pct >= crit { return 2 }
        if pct >= warn { return 1 }
        return 0
    }
}

// MARK: - Marktspeur

struct MarktspeurSnapshot: Codable, Hashable {
    struct Item: Codable, Hashable {
        var id: String
        var title: String
        var priceCents: Int?
        var priceType: String?
        var city: String
        var imageURL: String?
        var verdict: String?
        var score: Int?
        var isNew: Bool
    }

    struct Search: Codable, Hashable {
        var id: Int
        var name: String
        var active: Bool
        var newInTop: Int
        var nextRun: Date?
        var reportAt: Date?
        /// Beste eerst; 1 uit de lijst, tot 3 zodra de details geladen zijn.
        var items: [Item]
    }

    var updatedAt: Date
    var searches: [Search]

    /// Gekozen zoekopdracht, anders de eerste actieve (of de eerste).
    func search(_ id: Int?) -> Search? {
        if let id, let s = searches.first(where: { $0.id == id }) { return s }
        return searches.first(where: \.active) ?? searches.first
    }
}

// MARK: - Actual

struct ActualSnapshot: Codable, Hashable {
    struct Upload: Codable, Hashable {
        var id: Int
        /// sent | processing | categorizing | ok | error | stuck
        var status: String
        var bank: String?
        var date: Date?
        var filename: String
        var added: Int
        var aiCount: Int
        var skipped: Bool
        var error: String?

        var isBusy: Bool { ["sent", "processing", "categorizing"].contains(status) }

        var statusLabel: String {
            if skipped { return "Overgeslagen" }
            switch status {
            case "sent": return "Wacht op importer"
            case "processing": return "Importeren…"
            case "categorizing": return "Claude deelt in…"
            case "ok": return "Geïmporteerd"
            case "error": return "Mislukt"
            case "stuck": return "Niet opgepakt"
            default: return status
            }
        }
    }

    var updatedAt: Date
    var latest: Upload?
}

// MARK: - Opslag

/// Leest/schrijft momentopnames als JSON in de gedeelde map (App Group).
enum SnapshotStore {
    private static func url(_ name: String) -> URL {
        SharedEnvironment.sharedDirectory.appendingPathComponent("\(name).json")
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }

    static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url(name), options: .atomic)
    }

    static func loadRaw(_ name: String) -> Data? { try? Data(contentsOf: url(name)) }
    static func saveRaw(_ data: Data, _ name: String) { try? data.write(to: url(name), options: .atomic) }

    static var servers: ServersSnapshot? { load(ServersSnapshot.self, "servers") }
    static var marktspeur: MarktspeurSnapshot? { load(MarktspeurSnapshot.self, "marktspeur") }
    static var actual: ActualSnapshot? { load(ActualSnapshot.self, "actual") }
}
