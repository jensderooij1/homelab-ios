import Foundation

// Modellen voor Marktspeur. Alles wordt handmatig uit `JSONValue` gelezen, zodat een
// onverwachte null of ontbrekend veld nooit het hele scherm leeg laat.

extension JSONValue {
    /// Tekst of getal als string; "" bij null/ontbrekend.
    var msStr: String { displayString ?? "" }
    /// Niet-lege tekst of nil.
    var msText: String? { let s = msStr.trimmingCharacters(in: .whitespacesAndNewlines); return s.isEmpty ? nil : s }
    var msStrings: [String] { array?.compactMap { $0.displayString } ?? [] }
    var msDate: Date? {
        if let s = string { return DateParsing.parse(s) }
        if let n = double { return DateParsing.date(fromEpoch: n) }
        return nil
    }
    /// Alleen https-URL's (zoals de webversie).
    var msURL: URL? {
        guard let s = string, s.hasPrefix("https://") else { return nil }
        return URL(string: s)
    }
    var msBool: Bool { bool ?? ((int ?? 0) != 0) }
}

// MARK: - Settings

struct MSSettings {
    var loggedIn = false
    var tokenSource: String?
    var zipCode = ""
    var model = ""
    var effort = "medium"
    var webhookURL = ""
    var appURL = ""
    var models: [String] = []
    var efforts: [String] = []
    var smtpUser = ""
    var smtpFrom = ""
    var smtpHost = ""
    var hasSmtpPassword = false
    var mailConfigured = false

    init() {}

    init(_ v: JSONValue) {
        loggedIn = v["logged_in"]?.msBool ?? false
        tokenSource = v["token_source"]?.msText
        zipCode = v["postcode"]?.msStr ?? ""
        model = v["model"]?.msStr ?? ""
        effort = v["effort"]?.msText ?? "medium"
        webhookURL = v["webhook_url"]?.msStr ?? ""
        appURL = v["app_url"]?.msStr ?? ""
        models = v["models"]?.msStrings ?? []
        efforts = v["efforts"]?.msStrings ?? []
        smtpUser = v["smtp_user"]?.msStr ?? ""
        smtpFrom = v["smtp_from"]?.msStr ?? ""
        smtpHost = v["smtp_host"]?.msStr ?? ""
        hasSmtpPassword = v["has_smtp_password"]?.msBool ?? false
        mailConfigured = v["mail_configured"]?.msBool ?? false
    }

    static let modelLabels = [
        "claude-opus-5-5": "Opus 5.5 (beste)",
        "claude-sonnet-5-5": "Sonnet 5.5 (sneller, zuiniger)",
        "claude-haiku-5-5": "Haiku 5.5 (snelst)",
    ]
    static let effortLabels = ["low": "Laag", "medium": "Normaal", "high": "Hoog", "xhigh": "Zeer hoog"]
}

// MARK: - Runs

struct MSLogLine: Hashable {
    let date: Date?
    let message: String
}

struct MSRun: Identifiable {
    let id: Int
    var searchID: Int
    var trigger: String
    var status: String
    var startedAt: Date?
    var finishedAt: Date?
    var nFound: Int
    var nNew: Int
    var error: String?
    var log: [MSLogLine]
    var usage: JSONValue?
    var report: MSReport?

    init?(_ v: JSONValue?) {
        guard let v, let id = v["id"]?.int else { return nil }
        self.id = id
        searchID = v["search_id"]?.int ?? 0
        trigger = v["trigger"]?.msStr ?? ""
        status = v["status"]?.msStr ?? ""
        startedAt = v["started_at"]?.msDate
        finishedAt = v["finished_at"]?.msDate
        nFound = v["n_found"]?.int ?? 0
        nNew = v["n_new"]?.int ?? 0
        error = v["error"]?.msText
        log = (v["log"]?.array ?? []).map { MSLogLine(date: $0["t"]?.msDate, message: $0["msg"]?.msStr ?? "") }
        usage = v["usage"].flatMap { $0.isNull ? nil : $0 }
        report = MSReport(v["report"])
    }

    var isBusy: Bool { status == "queued" || status == "running" }
    var isManual: Bool { trigger == "manual" }

    var duration: TimeInterval? {
        guard let s = startedAt, let f = finishedAt else { return nil }
        return max(0, f.timeIntervalSince(s))
    }

    var statusLabel: (String, StatusKind) {
        switch status {
        case "ok": ("Rapport", .ok)
        case "unchanged": ("Geen wijziging", .neutral)
        case "error": ("Mislukt", .fail)
        case "running": ("Bezig", .info)
        case "queued": ("Wachtrij", .info)
        default: (status, .neutral)
        }
    }
}

// MARK: - Report

struct MSListingSnap {
    var title = ""
    var priceCents: Int?
    var priceType: String?
    var city = ""
    var distanceKm: Int?
    var image: URL?
    var url: URL?
    var sellerName: String?
    var date: String?

    init() {}

    init(_ v: JSONValue?) {
        guard let v else { return }
        title = v["title"]?.msStr ?? ""
        priceCents = v["price_cents"]?.int
        priceType = v["price_type"]?.msText
        city = v["city"]?.msStr ?? ""
        distanceKm = v["distance_km"]?.int
        image = v["image"]?.msURL
        url = v["url"]?.msURL
        sellerName = v["seller_name"]?.msText
        date = v["date"]?.msText
    }

    var priceText: String { MSFormat.price(cents: priceCents, type: priceType) }
    var priceTypeText: String { MSFormat.priceTypeLabel(priceType) }
    var whereText: String { MSFormat.place(city: city, km: distanceKm) }
}

struct MSTopItem {
    var itemID: String
    var name: String
    var specs: [String]
    var priceNote: String?
    var why: String?
    var drawback: String?
    var questions: [String]
    var redFlags: [String]
    var score: Int?
    var listing: MSListingSnap
    var isNew: Bool
    var prevRank: Int?

    init?(_ v: JSONValue?) {
        guard let v, v.object != nil else { return nil }
        itemID = v["item_id"]?.msStr ?? ""
        listing = MSListingSnap(v["listing"])
        name = v["name"]?.msText ?? listing.title
        specs = v["specs"]?.msStrings ?? []
        priceNote = v["price_note"]?.msText
        why = v["why"]?.msText
        drawback = v["drawback"]?.msText
        questions = v["questions"]?.msStrings ?? []
        redFlags = v["red_flags"]?.msStrings ?? []
        score = v["score"]?.int
        isNew = v["is_new"]?.msBool ?? false
        prevRank = v["prev_rank"]?.int
    }

    /// Positieverandering t.o.v. de vorige top (index is 0-gebaseerd).
    func movement(at index: Int) -> (String, StatusKind)? {
        guard let prev = prevRank else { return isNew ? ("Nieuw", .ok) : nil }
        let now = index + 1
        if prev > now { return ("▲ \(prev - now)", .ok) }
        if prev < now { return ("▼ \(now - prev)", .warn) }
        return nil
    }
}

struct MSExcluded {
    var itemID: String
    var reason: String
    var title: String
    var url: URL?
    var priceCents: Int?

    init(_ v: JSONValue) {
        itemID = v["item_id"]?.msStr ?? ""
        reason = v["reason"]?.msStr ?? ""
        title = v["title"]?.msText ?? itemID
        url = v["url"]?.msURL
        priceCents = v["price_cents"]?.int
    }
}

struct MSReport {
    var summary: String?
    var columns: [String]
    var top: [MSTopItem]
    var excluded: [MSExcluded]
    var firstChoice: String?
    var honestNote: String?

    init?(_ v: JSONValue?) {
        guard let v, v.object != nil else { return nil }
        summary = v["summary"]?.msText
        columns = v["columns"]?.msStrings ?? []
        top = (v["top"]?.array ?? []).compactMap { MSTopItem($0) }
        excluded = (v["excluded"]?.array ?? []).map { MSExcluded($0) }
        firstChoice = v["first_choice"]?.msText
        honestNote = v["honest_note"]?.msText
    }
}

// MARK: - Plan

struct MSPlan {
    var queries: [String] = []
    var excludeTerms: [String] = []
    var minPrice: Double?
    var maxPrice: Double?
    var distanceKm: Int?
    var zipCode: String?
    var includeBusiness = false
    var topN = 5

    init?(_ v: JSONValue?) {
        guard let v, v.object != nil else { return nil }
        queries = v["queries"]?.msStrings ?? []
        excludeTerms = v["exclude_terms"]?.msStrings ?? []
        minPrice = v["min_price_eur"]?.double
        maxPrice = v["max_price_eur"]?.double
        distanceKm = v["distance_km"]?.int
        zipCode = v["postcode"]?.msText
        includeBusiness = v["include_business"]?.msBool ?? false
        topN = v["top_n"]?.int ?? 5
    }

    var json: JSONValue {
        func num(_ d: Double?) -> JSONValue { d.map { .number($0) } ?? .null }
        return .object([
            "queries": .array(queries.map { .string($0) }),
            "exclude_terms": .array(excludeTerms.map { .string($0) }),
            "min_price_eur": num(minPrice),
            "max_price_eur": num(maxPrice),
            "distance_km": num(distanceKm.map(Double.init)),
            "top_n": .number(Double(topN)),
            "include_business": .bool(includeBusiness),
        ])
    }
}

// MARK: - Search

struct MSSearch: Identifiable {
    let id: Int
    var name: String
    var brief: String
    var zipCode: String
    var schedule: [String]
    var active: Bool
    var plan: MSPlan?
    var emailTo: String
    var emailMode: String
    var mailError: String?
    var mailErrorAt: Date?
    var lastRun: MSRun?
    var reportRunID: Int?
    var reportAt: Date?
    var nextRun: Date?
    var topCount: Int
    var top1: MSTopItem?
    var newInTop: Int
    var report: MSReport?

    init?(_ v: JSONValue) {
        guard let id = v["id"]?.int else { return nil }
        self.id = id
        name = v["name"]?.msStr ?? ""
        brief = v["brief"]?.msStr ?? ""
        zipCode = v["postcode"]?.msStr ?? ""
        schedule = v["schedule"]?.msStrings ?? []
        active = v["active"]?.msBool ?? false
        plan = MSPlan(v["plan"])
        emailTo = v["email_to"]?.msStr ?? ""
        emailMode = v["email_mode"]?.msText ?? "off"
        mailError = v["mail_error"]?.msText
        mailErrorAt = v["mail_error_at"]?.msDate
        lastRun = MSRun(v["last_run"])
        reportRunID = v["report_run_id"]?.int
        reportAt = v["report_at"]?.msDate
        nextRun = v["next_run"]?.msDate
        topCount = v["top_count"]?.int ?? 0
        top1 = MSTopItem(v["top1"])
        newInTop = v["new_in_top"]?.int ?? 0
        report = MSReport(v["report"])
    }

    var displayName: String { name.isEmpty ? "Nieuwe zoekopdracht" : name }
    var isBusy: Bool { lastRun?.isBusy ?? false }

    /// Statuspil zoals in de webversie.
    var status: (String, StatusKind) {
        if let lr = lastRun, lr.isBusy { return (lr.status == "queued" ? "In de wachtrij" : "Bezig met zoeken", .info) }
        if lastRun?.status == "error" { return ("Fout bij laatste run", .fail) }
        if mailError != nil { return ("Mailen mislukt", .fail) }
        if !active { return ("Gepauzeerd", .neutral) }
        if newInTop > 0 { return ("\(newInTop) nieuw in top", .ok) }
        if let d = lastRun?.finishedAt ?? reportAt, reportAt != nil { return ("Bijgewerkt \(MSFormat.when(d))", .neutral) }
        return ("Nog geen resultaat", .neutral)
    }
}

// MARK: - Listings ("Alles")

struct MSListing: Identifiable {
    var id: String { itemID }
    var itemID: String
    var snap: MSListingSnap
    var firstSeen: Date?
    var active: Bool
    var isNew: Bool
    var rank: Int?
    var excludedReason: String?

    init(_ v: JSONValue) {
        itemID = v["item_id"]?.msStr ?? UUID().uuidString
        snap = MSListingSnap(v)
        firstSeen = v["first_seen"]?.msDate
        active = v["active"]?.msBool ?? false
        isNew = v["is_new"]?.msBool ?? false
        rank = v["rank"]?.int
        excludedReason = v["excluded_reason"]?.msText
    }
}

// MARK: - Formatting

enum MSFormat {
    private static let nl = Locale(identifier: "nl_NL")

    static let priceTypes = [
        "FIXED": "", "MIN_BID": "bieden vanaf", "FAST_BID": "bieden", "NEGOTIABLE": "t.e.a.b.",
        "SEE_DESCRIPTION": "zie omschrijving", "FREE": "gratis", "NOTK": "n.o.t.k.",
        "RESERVED": "gereserveerd", "EXCHANGE": "ruilen", "ON_REQUEST": "op aanvraag",
    ]

    static func priceTypeLabel(_ t: String?) -> String { t.flatMap { priceTypes[$0] } ?? "" }

    /// "€ 250" of "Bieden".
    static func euro(_ cents: Int?) -> String {
        guard let cents, cents > 0 else { return "Bieden" }
        return "€ " + (Double(cents) / 100).formatted(.number.precision(.fractionLength(0)).locale(nl))
    }

    static func euro(amount: Double) -> String {
        "€ " + amount.formatted(.number.precision(.fractionLength(0...2)).locale(nl))
    }

    /// Prijs als hoofdtekst: bedrag, of de prijsvorm als er geen bedrag is.
    static func price(cents: Int?, type: String?) -> String {
        if let cents, cents > 0 { return euro(cents) }
        let t = priceTypeLabel(type)
        return t.isEmpty ? "Bieden" : t.prefix(1).uppercased() + t.dropFirst()
    }

    static func place(city: String, km: Int?) -> String {
        [city.isEmpty ? nil : city, km.map { "\($0) km" }].compactMap { $0 }.joined(separator: " · ")
    }

    static func hhmm(_ d: Date) -> String {
        d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(nl))
    }

    /// Zoals `when()` in de webversie: "zojuist", "5 min geleden", "vandaag 14:05", "morgen 08:15", "wo 3 dec 14:05".
    static func when(_ d: Date, now: Date = Date()) -> String {
        let cal = Calendar.current
        let diff = now.timeIntervalSince(d)
        if diff < 0 {
            if cal.isDate(d, inSameDayAs: now) { return "vandaag \(hhmm(d))" }
            if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(d, inSameDayAs: t) { return "morgen \(hhmm(d))" }
            return d.formatted(.dateTime.weekday(.abbreviated).locale(nl)) + " " + hhmm(d)
        }
        if diff < 60 { return "zojuist" }
        if diff < 3600 { return "\(Int(diff / 60)) min geleden" }
        if cal.isDate(d, inSameDayAs: now) { return "vandaag \(hhmm(d))" }
        if diff < 7 * 86_400 {
            return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(nl)) + " " + hhmm(d)
        }
        return d.formatted(.dateTime.day().month(.twoDigits).year().locale(nl))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        return s < 90 ? "\(s) s" : "\(Int((Double(s) / 60).rounded())) min"
    }
}
