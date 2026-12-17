import Foundation
import UniformTypeIdentifiers

// MARK: - API-modellen (`GET /api/fleet/uploads` → fleet-API `/api/uploads`)

struct ActualUploadsResponse: Decodable {
    let uploads: [ActualUpload]

    enum CodingKeys: String, CodingKey { case uploads }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Eén kapotte regel mag de lijst niet leegmaken.
        let raw = c.actualOpt([ActualLenient<ActualUpload>].self, .uploads) ?? []
        uploads = raw.compactMap(\.value)
    }
}

/// Decodeert een element, of `nil` als dat mislukt (zonder de hele array te laten falen).
struct ActualLenient<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

enum ActualUploadStatus: Equatable {
    case sent, processing, categorizing, ok, error, stuck
    case other(String)

    init(_ raw: String) {
        switch raw {
        case "sent": self = .sent
        case "processing": self = .processing
        case "categorizing": self = .categorizing
        case "ok": self = .ok
        case "error": self = .error
        case "stuck": self = .stuck
        default: self = .other(raw)
        }
    }

    /// Nog bezig: dan pollt de lijst elke 3 s in plaats van elke 30 s.
    var isBusy: Bool { self == .sent || self == .processing || self == .categorizing }
    var isFinished: Bool { self == .ok || self == .error || self == .stuck }

    var label: String {
        switch self {
        case .sent: "Wacht op importer…"
        case .processing: "Importeren…"
        case .categorizing: "Claude deelt in…"
        case .ok: "Geïmporteerd"
        case .error: "Mislukt"
        case .stuck: "Niet opgepakt"
        case .other(let s): s
        }
    }

    var kind: StatusKind {
        switch self {
        case .sent, .processing, .categorizing: .info
        case .ok: .ok
        case .error: .fail
        case .stuck: .warn
        case .other: .neutral
        }
    }
}

/// Resultaat per rekening, zoals de actual-importer het terugschrijft.
struct ActualAccountResult: Decodable, Hashable {
    var account: String
    var rows: Int
    var added: Int
    var updated: Int
    var categorized: Int
    var uncategorized: Int
    var from: String?
    var to: String?
    var skipped: Bool
    var reason: String?

    enum CodingKeys: String, CodingKey {
        case account, rows, added, updated, categorized, uncategorized, from, to, skipped, reason
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        account = c.actualOpt(String.self, .account) ?? "Onbekende rekening"
        rows = c.actualInt(.rows)
        added = c.actualInt(.added)
        updated = c.actualInt(.updated)
        categorized = c.actualInt(.categorized)
        uncategorized = c.actualInt(.uncategorized)
        from = c.actualOpt(String.self, .from)
        to = c.actualOpt(String.self, .to)
        skipped = c.actualOpt(Bool.self, .skipped) ?? false
        reason = c.actualOpt(String.self, .reason)
    }
}

/// Een transactie die Claude heeft ingedeeld.
struct ActualAIItem: Decodable, Hashable, Identifiable {
    var id: String
    var date: String?
    /// Bedrag in centen (negatief = uitgave).
    var amount: Double
    var payee: String?
    var merchant: String?
    var account: String?
    var category: String
    var reason: String?
    var corrected: Bool

    var displayName: String {
        if let m = merchant, !m.isEmpty { return m }
        if let p = payee, !p.isEmpty { return p }
        return "Onbekend"
    }

    enum CodingKeys: String, CodingKey { case id, date, amount, payee, merchant, account, category, reason, corrected }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        date = c.actualOpt(String.self, .date)
        amount = c.actualOpt(Double.self, .amount) ?? 0
        payee = c.actualOpt(String.self, .payee)
        merchant = c.actualOpt(String.self, .merchant)
        account = c.actualOpt(String.self, .account)
        category = c.actualOpt(String.self, .category) ?? ""
        reason = c.actualOpt(String.self, .reason)
        corrected = c.actualOpt(Bool.self, .corrected) ?? false
    }
}

/// Claude-indeling van een upload: de ingedeelde transacties plus de categorielijst
/// van Actual (dezelfde lijst die de web-dropdown gebruikt).
struct ActualAI: Decodable, Hashable {
    var items: [ActualAIItem]
    var categories: [String]
    var error: String?

    enum CodingKeys: String, CodingKey { case items, categories, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = c.actualOpt([ActualLenient<ActualAIItem>].self, .items)
        items = (raw ?? []).compactMap(\.value)
        categories = c.actualOpt([String].self, .categories) ?? []
        error = c.actualOpt(String.self, .error)
    }
}

struct ActualUpload: Decodable, Identifiable, Hashable {
    var id: Int
    var date: Date?
    var user: String?
    var filename: String
    var bank: String?
    var size: Int
    var status: ActualUploadStatus
    var result: [ActualAccountResult]
    var error: String?
    var ai: ActualAI?

    enum CodingKeys: String, CodingKey { case id, ts, user, filename, bank, size, status, result, error, ai }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        if let ts = c.actualOpt(Double.self, .ts) {
            date = Date(timeIntervalSince1970: ts)
        } else {
            date = try? c.decodeDateIfPresent(forKey: .ts)
        }
        user = c.actualOpt(String.self, .user)
        filename = c.actualOpt(String.self, .filename) ?? "export"
        bank = c.actualOpt(String.self, .bank)
        size = c.actualInt(.size)
        status = ActualUploadStatus(c.actualOpt(String.self, .status) ?? "")
        let raw = c.actualOpt([ActualLenient<ActualAccountResult>].self, .result)
        result = (raw ?? []).compactMap(\.value)
        error = c.actualOpt(String.self, .error)
        ai = c.actualOpt(ActualAI.self, .ai)
    }

    /// Alle rekeningen overgeslagen (onbekende rekening).
    var allSkipped: Bool { status == .ok && !result.isEmpty && result.allSatisfy(\.skipped) }

    var badgeLabel: String { allSkipped ? "Overgeslagen" : status.label }
    var badgeKind: StatusKind { allSkipped ? .warn : status.kind }

    var totalAdded: Int { result.reduce(0) { $0 + $1.added } }
    var totalUpdated: Int { result.reduce(0) { $0 + $1.updated } }
    var totalRows: Int { result.reduce(0) { $0 + $1.rows } }
    var totalCategorized: Int { result.reduce(0) { $0 + $1.categorized } }
    var totalUncategorized: Int { result.reduce(0) { $0 + $1.uncategorized } }

    /// Korte samenvatting voor in de lijst (zelfde tekst als de webversie).
    var summary: String {
        switch status {
        case .ok:
            if allSkipped { return "Niets geïmporteerd: onbekende rekening" }
            let added = totalAdded
            let ai = self.ai?.items.count ?? 0
            guard added > 0 else { return "Geen nieuwe transacties, alles stond er al in" }
            let base = ActualFormat.plural(added, "nieuwe transactie", "nieuwe transacties")
            return ai > 0 ? "\(base), \(ai) door Claude ingedeeld" : base
        case .error:
            let firstLine = (error ?? "").components(separatedBy: "\n").first ?? ""
            return String(firstLine.prefix(90))
        case .stuck:
            return "De importer heeft het na 3 minuten nog niet opgepakt"
        default:
            return ""
        }
    }
}

extension ActualUploadStatus: Hashable {}

extension KeyedDecodingContainer {
    func actualOpt<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        guard let value = try? decodeIfPresent(type, forKey: key) else { return nil }
        return value
    }

    func actualInt(_ key: Key) -> Int {
        if let i = actualOpt(Int.self, key) { return i }
        if let d = actualOpt(Double.self, key) { return Int(d) }
        return 0
    }
}

/// Antwoord van `POST /api/fleet/upload`.
struct ActualUploadReply: Decodable {
    var id: Int?
    var bank: String?
    var duplicateOf: Double?
    var needBank: Bool
    var error: String?

    enum CodingKeys: String, CodingKey {
        case id, bank, error
        case duplicateOf = "duplicate_of"
        case needBank = "need_bank"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.actualOpt(Int.self, .id)
        bank = c.actualOpt(String.self, .bank)
        duplicateOf = c.actualOpt(Double.self, .duplicateOf)
        needBank = c.actualOpt(Bool.self, .needBank) ?? false
        error = c.actualOpt(String.self, .error)
    }
}

/// Antwoord van `POST /api/fleet/uploads/{id}/recategorize`.
struct ActualRecategorizeReply: Decodable {
    var ok: Bool?
    var merchant: String?
}

struct ActualRecategorizeBody: Encodable {
    let txid: String
    let category: String
}

// MARK: - Bank

/// Een bank zoals de fleet-API hem kent: `id` gaat mee als `X-Bank`, `displayName` komt terug in uploads.
/// De lijst komt uit de buildconfiguratie (`AppConfig.banks`).
struct ActualBank: Hashable, Identifiable {
    let id: String
    let displayName: String

    static var allCases: [ActualBank] {
        AppConfig.banks.map { ActualBank(id: $0.id, displayName: $0.name) }
    }

    init(id: String, displayName: String) {
        self.id = id
        self.displayName = displayName
    }

    /// Bank bij de naam uit een upload; onbekende namen krijgen een afgeleide id.
    init?(displayName: String?) {
        guard let name = displayName?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        self = Self.allCases.first { $0.displayName.caseInsensitiveCompare(name) == .orderedSame }
            ?? ActualBank(id: name.lowercased(), displayName: name)
    }
}

enum ActualBankDetection: Equatable {
    /// Ziet eruit als een bankexport; de fleet-API herkent de bank zelf (en vraagt het bij twijfel).
    case auto
    /// Geen bankexport.
    case bad

    /// Alleen een snelle vormcontrole: Excel (OLE/zip) of een CSV met een kopregel.
    static func detect(data: Data, filename: String) -> ActualBankDetection {
        let low = filename.lowercased()
        let head = data.prefix(4096)
        if low.hasSuffix(".xls") || low.hasSuffix(".xlsx") {
            let ole = head.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) || head.starts(with: [0x50, 0x4B])
            return ole ? .auto : .bad
        }
        if low.hasSuffix(".csv") {
            var text = String(decoding: head, as: UTF8.self)
            if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
            guard let first = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).first else { return .bad }
            let cols = first.replacingOccurrences(of: ",", with: ";").split(separator: ";", omittingEmptySubsequences: false)
            return cols.count >= 3 ? .auto : .bad
        }
        return .bad
    }
}

/// Een bestand dat klaarstaat om te uploaden.
struct ActualFile: Identifiable {
    let id = UUID()
    let name: String
    let data: Data
    /// Handmatig gekozen bank (`X-Bank`); `nil` = laat de fleet-API herkennen.
    var bank: ActualBank?

    var detection: ActualBankDetection { ActualBankDetection.detect(data: data, filename: name) }

    static let maxSize = 20 * 1_048_576

    static let contentTypes: [UTType] = {
        var types: [UTType] = [.commaSeparatedText]
        if let xls = UTType("com.microsoft.excel.xls") { types.append(xls) }
        if let xlsx = UTType("org.openxmlformats.spreadsheetml.sheet") { types.append(xlsx) }
        return types
    }()
}

// MARK: - Opmaak

enum ActualFormat {
    static let nl = Locale(identifier: "nl_NL")

    static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        "\(n) \(n == 1 ? one : many)"
    }

    /// Zoals `when()` op het web: "vandaag 14:05", "gisteren 14:05", "12 dec 14:05".
    static func when(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "—" }
        let cal = Calendar.current
        let time = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(nl))
        if cal.isDateInToday(date) { return "vandaag \(time)" }
        if cal.isDateInYesterday(date) { return "gisteren \(time)" }
        if cal.isDateInTomorrow(date) { return "morgen \(time)" }
        var style = Date.FormatStyle(locale: nl).day().month(.abbreviated)
        if !cal.isDate(date, equalTo: now, toGranularity: .year) { style = style.year() }
        return "\(date.formatted(style)) \(time)"
    }

    /// Kort, zoals de datumkolom in Mail: "14:05" (vandaag), "gisteren", "1 dec" (of "1 dec 2025").
    static func short(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "—" }
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            return date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(nl))
        }
        if cal.isDateInYesterday(date) { return "gisteren" }
        var style = Date.FormatStyle(locale: nl).day().month(.abbreviated)
        if !cal.isDate(date, equalTo: now, toGranularity: .year) { style = style.year() }
        return date.formatted(style)
    }

    /// "2026-11-29" → "29 nov".
    static func day(_ iso: String?) -> String {
        guard let iso, let d = DateParsing.parse(iso + "T12:00:00") ?? DateParsing.parse(iso) else { return iso ?? "" }
        return d.formatted(Date.FormatStyle(locale: nl).day().month(.abbreviated))
    }

    /// Centen → "€ -9,09".
    static func euro(cents: Double) -> String { Formatters.euro(cents / 100) }

    /// Zoals `encodeURIComponent` (de fleet-API doet `unquote` op `X-Filename`).
    static func uriComponent(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? "export"
    }
}
