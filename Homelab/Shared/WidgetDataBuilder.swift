import Foundation

/// Zet API-antwoorden (als `JSONValue`) om in widget-momentopnames. Wordt door de app én de
/// widget gebruikt, zodat er maar één vertaling is. Soepel: ontbrekende velden geven nooit een fout.
enum WidgetDataBuilder {
    // MARK: - Hulpjes

    private static func str(_ v: JSONValue?) -> String? {
        guard let s = v?.displayString?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    private static func flag(_ v: JSONValue?) -> Bool { v?.bool ?? ((v?.int ?? 0) != 0) }

    private static func date(_ v: JSONValue?) -> Date? {
        guard let v else { return nil }
        if let n = v.double, n > 0 { return DateParsing.date(fromEpoch: n) }
        if let s = v.string { return DateParsing.parse(s) }
        return nil
    }

    private static func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    // MARK: - Servernamen (`/static/fleet/names.json`)

    struct HostNames {
        var names: [String: String] = [:]
        var short: [String: String] = [:]

        init(names: [String: String] = [:], short: [String: String] = [:]) {
            self.names = names
            self.short = short
        }

        init(data: Data?) {
            guard let data, let v = try? JSONDecoder().decode(JSONValue.self, from: data) else { return }
            names = (v["names"]?.object ?? [:]).compactMapValues(\.string)
            short = (v["short"]?.object ?? [:]).compactMapValues(\.string)
        }

        func name(_ h: String) -> String {
            if let n = names[h] { return n }
            return h.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        }

        func shortName(_ h: String) -> String { short[h] ?? name(h) }
    }

    // MARK: - Servers

    /// `overview` = `/api/fleet/overview`, `runs` = `/api/fleet/runs?limit=…` (optioneel).
    static func servers(overview: JSONValue, runs: JSONValue?, names: HostNames, now: Date = Date()) -> ServersSnapshot {
        let warn = overview["thresholds"]?["warn"]?.int ?? 80
        let crit = overview["thresholds"]?["crit"]?.int ?? 90

        let hosts: [ServersSnapshot.Host] = (overview["hosts"]?.array ?? []).compactMap { h in
            guard let name = h["host"]?.string else { return nil }
            return ServersSnapshot.Host(host: name, name: names.name(name), shortName: names.shortName(name), pct: h["pct"]?.int)
        }
        let problems: [ServersSnapshot.Problem] = (overview["problems"]?.array ?? []).map { p in
            let host = p["host"]?.string ?? ""
            return ServersSnapshot.Problem(host: host, name: names.name(host), type: p["type"]?.string ?? "failed",
                         text: str(p["text"]) ?? str(p["msg"]) ?? "probleem")
        }

        var running: ServersSnapshot.Running?
        if let r = overview["running"], r.object != nil {
            let runHosts = r["hosts"]?.array ?? []
            let done = runHosts.filter { $0["status"]?.string != "running" }.count
            let total = max(r["inventory_total"]?.int ?? 0, r["hosts_total"]?.int ?? 0, 1)
            running = ServersSnapshot.Running(label: runLabel(r, names: names), done: min(done, total), total: total)
        }

        var lastUpdate: Date?
        var lastSummary: String?
        if let lu = overview["last_update"], lu.object != nil {
            lastUpdate = date(lu["started"])
            lastSummary = plural(lu["packages"]?.int ?? 0, "pakket", "pakketten") + " · "
                + plural(lu["containers_updated"]?.int ?? 0, "container", "containers")
        }
        let next = (overview["schedule"]?.array ?? [])
            .first { $0["kind"]?.string == "update" }
            .flatMap { date($0["at"]) }

        let severity: ServersSnapshot.Severity
        if running != nil { severity = .running }
        else if overview["last_any"]?.object == nil { severity = .empty }
        else if problems.isEmpty { severity = .ok }
        else { severity = problems.contains { $0.type != "disk" } ? .fail : .warn }

        let recent: [ServersSnapshot.Run] = (runs?["runs"]?.array ?? []).prefix(4).compactMap { r in
            guard let id = r["id"]?.int else { return nil }
            let status = r["status"]?.string ?? "ok"
            let failed = (r["hosts_failed"]?.int ?? 0) + (r["disk_warn"]?.int ?? 0) > 0
            let state = status == "running" ? "running"
                : status == "interrupted" ? "interrupted"
                : (status == "problems" || failed) ? "problems"
                : flag(r["check_mode"]) ? "check" : "ok"
            var bits: [String] = []
            if let a = date(r["started"]), let b = date(r["ended"]) { bits.append(duration(b.timeIntervalSince(a))) }
            let packages = r["packages"]?.int ?? 0
            if r["kind"]?.string == "update", packages > 0 { bits.append(plural(packages, "pakket", "pakketten")) }
            let containers = r["containers_updated"]?.int ?? 0
            if containers > 0 { bits.append(plural(containers, "container", "containers")) }
            return ServersSnapshot.Run(id: id, label: runLabel(r, names: names), state: state, kind: r["kind"]?.string,
                         started: date(r["started"]), detail: bits.joined(separator: " · "))
        }

        return ServersSnapshot(
            updatedAt: now, hostCount: hosts.count, severity: severity, problems: problems, running: running,
            lastUpdate: lastUpdate, lastUpdateSummary: lastSummary, nextUpdate: next,
            hosts: hosts.sorted { ($0.pct ?? -1) > ($1.pct ?? -1) }, warn: warn, crit: crit, recentRuns: recent)
    }

    /// Zoals `FleetFormat.runLabel`.
    static func runLabel(_ r: JSONValue, names: HostNames) -> String {
        let kind = r["kind"]?.string
        let check = flag(r["check_mode"])
        let target = (r["limit_hosts"]?.string ?? "").split(separator: ",").map(String.init)
            .filter { !$0.isEmpty && $0 != "localhost" }.map(names.name).joined(separator: ", ")
        if !target.isEmpty && !check { return "\(kind == "disk" ? "Schijfcontrole" : "Update") · \(target)" }
        if check { return "Proefdraai" }
        if kind == "disk" { return "Schijfcontrole" }
        if kind == "update" { return (r["trigger"]?.string ?? "").hasPrefix("cron") ? "Wekelijkse update" : "Update-ronde" }
        return r["playbook"]?.string ?? "Run"
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        if s < 60 { return "\(s) s" }
        let m = s / 60
        return m < 60 ? "\(m) min" : "\(m / 60) u \(m % 60) min"
    }

    // MARK: - Marktspeur

    static func marktspeurItem(_ v: JSONValue?) -> MarktspeurSnapshot.Item? {
        guard let v, v.object != nil else { return nil }
        let listing = v["listing"]
        let title = str(v["name"]) ?? str(listing?["title"]) ?? "Advertentie"
        let image = listing?["image"]?.string.flatMap { $0.hasPrefix("https://") ? $0 : nil }
        return MarktspeurSnapshot.Item(id: str(v["item_id"]) ?? title, title: title, priceCents: listing?["price_cents"]?.int,
                     priceType: str(listing?["price_type"]), city: str(listing?["city"]) ?? "",
                     imageURL: image, verdict: verdict(str(v["why"])), score: v["score"]?.int,
                     isNew: flag(v["is_new"]))
    }

    /// Eerste zin van Claudes onderbouwing.
    private static func verdict(_ why: String?) -> String? {
        guard let why else { return nil }
        if let r = why.range(of: ". ") { return String(why[..<r.lowerBound]) + "." }
        return why
    }

    /// Eén zoekopdracht uit `/api/searches` (alleen `top1`) of `/api/searches/{id}` (met `report.top`).
    static func marktspeurSearch(_ v: JSONValue) -> MarktspeurSnapshot.Search? {
        guard let id = v["id"]?.int else { return nil }
        var items = (v["report"]?["top"]?.array ?? []).prefix(3).compactMap { marktspeurItem($0) }
        if items.isEmpty, let top1 = marktspeurItem(v["top1"]) { items = [top1] }
        return MarktspeurSnapshot.Search(id: id, name: str(v["name"]) ?? "Zoekopdracht", active: flag(v["active"]),
                     newInTop: v["new_in_top"]?.int ?? 0, nextRun: date(v["next_run"]),
                     reportAt: date(v["report_at"]), items: items)
    }

    /// Lijst (`/api/searches`); top-3's die eerder uit details kwamen blijven staan zolang #1 dezelfde is.
    static func marktspeur(list: JSONValue, previous: MarktspeurSnapshot?, now: Date = Date()) -> MarktspeurSnapshot {
        let searches = (list.array ?? []).compactMap { marktspeurSearch($0) }.map { s -> MarktspeurSnapshot.Search in
            var s = s
            if s.items.count < 2, let old = previous?.searches.first(where: { $0.id == s.id }),
               old.items.count > s.items.count, old.items.first?.id == s.items.first?.id {
                s.items = old.items
            }
            return s
        }
        return MarktspeurSnapshot(updatedAt: now, searches: searches)
    }

    /// Details van één zoekopdracht in een bestaande momentopname verwerken.
    static func merging(detail: JSONValue, into snapshot: MarktspeurSnapshot?, now: Date = Date()) -> MarktspeurSnapshot? {
        guard let search = marktspeurSearch(detail) else { return snapshot }
        var snap = snapshot ?? MarktspeurSnapshot(updatedAt: now, searches: [])
        if let i = snap.searches.firstIndex(where: { $0.id == search.id }) {
            snap.searches[i] = search
        } else {
            snap.searches.append(search)
        }
        return snap
    }

    // MARK: - Actual

    /// `uploads` = `/api/fleet/uploads`.
    static func actual(uploads: JSONValue, now: Date = Date()) -> ActualSnapshot {
        guard let u = uploads["uploads"]?[0], let id = u["id"]?.int else {
            return ActualSnapshot(updatedAt: now, latest: nil)
        }
        let result = u["result"]?.array ?? []
        let added = result.reduce(0) { $0 + ($1["added"]?.int ?? 0) }
        let skipped = u["status"]?.string == "ok" && !result.isEmpty && result.allSatisfy { flag($0["skipped"]) }
        let error = str(u["error"]).map { String(($0.components(separatedBy: "\n").first ?? $0).prefix(90)) }
        let upload = ActualSnapshot.Upload(
            id: id, status: u["status"]?.string ?? "", bank: str(u["bank"]), date: date(u["ts"]),
            filename: str(u["filename"]) ?? "export", added: added, aiCount: u["ai"]?["items"]?.array?.count ?? 0,
            skipped: skipped, error: error)
        return ActualSnapshot(updatedAt: now, latest: upload)
    }
}
