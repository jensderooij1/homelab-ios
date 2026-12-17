import Foundation

// Modellen voor de fleet-API (via /api/fleet/* op de backend).
// Alles wordt soepel gedecodeerd: een onverwachte null of ontbrekend veld mag nooit het hele
// scherm leeg laten. Tijden zijn epoch-seconden (Double).

extension KeyedDecodingContainer {
    /// Waarde of `nil` (ook bij een verkeerd type).
    func fleetValue<T: Decodable>(_ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }

    func fleetValue<T: Decodable>(_ key: Key, default fallback: T) -> T {
        fleetValue(key) ?? fallback
    }

    /// 0/1, true/false of afwezig.
    func fleetBool(_ key: Key) -> Bool {
        if let b: Bool = fleetValue(key) { return b }
        if let i: Int = fleetValue(key) { return i != 0 }
        if let d: Double = fleetValue(key) { return d != 0 }
        return false
    }

    /// Lijst waarvan onleesbare elementen worden overgeslagen.
    func fleetList<T: Decodable>(_ key: Key) -> [T] {
        guard let raw: [FleetLossy<T>] = fleetValue(key) else { return [] }
        return raw.compactMap(\.value)
    }
}

/// Element dat bij een decodeerfout `nil` wordt in plaats van de hele lijst te laten mislukken.
struct FleetLossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

enum FleetAPI {
    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }

    /// Decodeert een ruwe respons (fouten als `APIError.decoding`, zoals `APIClient.get`).
    static func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try decoder.decode(T.self, from: data) }
        catch { throw APIError.decoding(error.localizedDescription) }
    }
}

struct FleetThresholds: Decodable, Hashable {
    var warn: Int = 80
    var crit: Int = 90

    init() {}
    enum CodingKeys: String, CodingKey { case warn, crit }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        warn = c.fleetValue(.warn, default: 80)
        crit = c.fleetValue(.crit, default: 90)
    }
}

struct FleetDiskPoint: Decodable, Hashable, Identifiable {
    var t: Double
    var pct: Int?
    var id: Double { t }
    var date: Date { Date(timeIntervalSince1970: t) }

    enum CodingKeys: String, CodingKey { case t, pct }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = c.fleetValue(.t, default: 0)
        pct = c.fleetValue(.pct)
    }
}

struct FleetHostLastUpdate: Decodable, Hashable {
    var t: Double?
    var packages: Int
    var containers: Int
    var status: String
    var runId: Int?

    enum CodingKeys: String, CodingKey { case t, packages, containers, status, runId }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = c.fleetValue(.t)
        packages = c.fleetValue(.packages, default: 0)
        containers = c.fleetValue(.containers, default: 0)
        status = c.fleetValue(.status, default: "ok")
        runId = c.fleetValue(.runId)
    }
}

struct FleetHostError: Decodable, Hashable {
    var task: String
    var status: String
    var msg: String

    enum CodingKeys: String, CodingKey { case task, status, msg }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        task = c.fleetValue(.task, default: "")
        status = c.fleetValue(.status, default: "failed")
        if let s: String = c.fleetValue(.msg) { msg = s }
        else if let v: JSONValue = c.fleetValue(.msg), !v.isNull { msg = v.displayString ?? "\(v)" }
        else { msg = "" }
    }
}

/// Eén server in het overzicht (`/api/overview` → hosts).
struct FleetHost: Decodable, Hashable, Identifiable {
    var host: String
    var group: String?
    var ip: String?
    var status: String
    var lastSeen: Double?
    var lastRunId: Int?
    var pct: Int?
    var used: Int64?
    var size: Int64?
    var diskHist: [FleetDiskPoint]
    var lastUpdate: FleetHostLastUpdate?
    var errors: [FleetHostError]

    var id: String { host }
    var isDocker: Bool { group == "docker" }

    enum CodingKeys: String, CodingKey {
        case host, group, ip, status, lastSeen, lastRunId, pct, used, size, diskHist, lastUpdate, errors
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        host = try c.decode(String.self, forKey: .host)
        group = c.fleetValue(.group)
        ip = c.fleetValue(.ip)
        status = c.fleetValue(.status, default: "unknown")
        lastSeen = c.fleetValue(.lastSeen)
        lastRunId = c.fleetValue(.lastRunId)
        pct = c.fleetValue(.pct)
        used = c.fleetValue(.used)
        size = c.fleetValue(.size)
        diskHist = c.fleetList(.diskHist)
        lastUpdate = c.fleetValue(.lastUpdate)
        errors = c.fleetList(.errors)
    }
}

struct FleetProblem: Decodable, Hashable, Identifiable {
    var host: String
    var type: String
    var runId: Int?
    var text: String
    var msg: String

    var id: String { "\(host)|\(type)" }

    enum CodingKeys: String, CodingKey { case host, type, runId, text, msg }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        host = c.fleetValue(.host, default: "")
        type = c.fleetValue(.type, default: "failed")
        runId = c.fleetValue(.runId)
        text = c.fleetValue(.text, default: "")
        msg = c.fleetValue(.msg, default: "")
    }
}

struct FleetScheduleItem: Decodable, Hashable {
    var kind: String
    var at: Double
    var rule: String?

    enum CodingKeys: String, CodingKey { case kind, at, rule }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = c.fleetValue(.kind, default: "other")
        at = c.fleetValue(.at, default: 0)
        rule = c.fleetValue(.rule)
    }
}

struct FleetContainerStack: Decodable, Hashable {
    var stack: String
    var updated: [String]
    var failed: Bool
    var error: String

    enum CodingKeys: String, CodingKey { case stack, updated, failed, error }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stack = c.fleetValue(.stack, default: "?")
        updated = c.fleetValue(.updated, default: [])
        failed = c.fleetBool(.failed)
        error = c.fleetValue(.error, default: "")
    }
}

struct FleetPullFailure: Decodable, Hashable {
    var stack: String

    enum CodingKeys: String, CodingKey { case stack }
    init(from decoder: Decoder) throws {
        if let c = try? decoder.container(keyedBy: CodingKeys.self) {
            stack = c.fleetValue(.stack, default: "?")
        } else {
            stack = (try? decoder.singleValueContainer().decode(String.self)) ?? "?"
        }
    }
}

/// Eén stap van een playbook-run (`events`).
struct FleetEvent: Decodable, Hashable {
    var host: String
    var task: String
    var play: String
    var status: String
    var duration: Double
    var msg: String
    var ts: Double

    enum CodingKeys: String, CodingKey { case host, task, play, status, duration, msg, ts }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        host = c.fleetValue(.host, default: "")
        task = c.fleetValue(.task, default: "")
        play = c.fleetValue(.play, default: "")
        status = c.fleetValue(.status, default: "ok")
        duration = c.fleetValue(.duration, default: 0)
        msg = c.fleetValue(.msg, default: "")
        ts = c.fleetValue(.ts, default: 0)
    }
}

/// Resultaat van één server in één run. Wordt gebruikt voor de servers in een run
/// (`/api/runs/{id}` → hosts, met `events`) én voor de geschiedenis van een server
/// (`/api/hosts/{naam}` → history, met run-velden als kind/started/trigger).
struct FleetHostResult: Decodable, Hashable, Identifiable {
    var runId: Int
    var host: String
    var status: String
    var usedStart: Int64?
    var usedEnd: Int64?
    var size: Int64?
    var freed: Int64
    var aptChanged: Int?
    var packages: [String]
    var newPackages: [String]
    var containers: [FleetContainerStack]
    var pullFailures: [FleetPullFailure]
    var dpkgRepaired: Bool
    var errors: [FleetHostError]
    var pctStart: Int?
    var pctEnd: Int?
    var containersUpdated: Int
    var events: [FleetEvent]
    // run-velden (alleen in de servergeschiedenis)
    var kind: String?
    var started: Double?
    var ended: Double?
    var trigger: String?
    var checkMode: Bool
    var runStatus: String?

    var id: String { "\(runId)|\(host)" }
    var packageCount: Int { packages.count + newPackages.count }
    var allPackages: [String] { packages + newPackages }

    enum CodingKeys: String, CodingKey {
        case runId, host, status, usedStart, usedEnd, size, freed, aptChanged, packages, newPackages, containers,
             pullFailures, dpkgRepaired, errors, pctStart, pctEnd, containersUpdated, events,
             kind, started, ended, trigger, checkMode, runStatus
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runId = c.fleetValue(.runId, default: 0)
        host = c.fleetValue(.host, default: "?")
        status = c.fleetValue(.status, default: "unknown")
        usedStart = c.fleetValue(.usedStart)
        usedEnd = c.fleetValue(.usedEnd)
        size = c.fleetValue(.size)
        freed = c.fleetValue(.freed, default: 0)
        aptChanged = c.fleetValue(.aptChanged)
        packages = c.fleetValue(.packages, default: [])
        newPackages = c.fleetValue(.newPackages, default: [])
        containers = c.fleetList(.containers)
        pullFailures = c.fleetList(.pullFailures)
        dpkgRepaired = c.fleetBool(.dpkgRepaired)
        errors = c.fleetList(.errors)
        pctStart = c.fleetValue(.pctStart)
        pctEnd = c.fleetValue(.pctEnd)
        containersUpdated = c.fleetValue(.containersUpdated, default: 0)
        events = c.fleetList(.events)
        kind = c.fleetValue(.kind)
        started = c.fleetValue(.started)
        ended = c.fleetValue(.ended)
        trigger = c.fleetValue(.trigger)
        checkMode = c.fleetBool(.checkMode)
        runStatus = c.fleetValue(.runStatus)
    }
}

/// Een playbook-run (samenvatting uit `/api/runs`, of volledig uit `/api/runs/{id}`).
struct FleetRun: Decodable, Hashable, Identifiable {
    var id: Int
    var playbook: String?
    var kind: String?
    var trigger: String?
    var checkMode: Bool
    var limitHosts: String?
    var started: Double?
    var ended: Double?
    var status: String
    var currentTask: String?
    var currentPlay: String?
    var hostsTotal: Int
    var hostsFailed: Int
    var hostsDone: Int
    var diskWarn: Int
    var freed: Int64
    var packages: Int
    var hostsUpdated: Int
    var containersUpdated: Int
    var dpkgRepaired: Int
    var inventoryTotal: Int?
    var hosts: [FleetHostResult]
    var notifyErrors: [FleetEvent]

    var isRunning: Bool { status == "running" }

    enum CodingKeys: String, CodingKey {
        case id, playbook, kind, trigger, checkMode, limitHosts, started, ended, status, currentTask, currentPlay,
             hostsTotal, hostsFailed, hostsDone, diskWarn, freed, packages, hostsUpdated, containersUpdated,
             dpkgRepaired, inventoryTotal, hosts, notifyErrors
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        playbook = c.fleetValue(.playbook)
        kind = c.fleetValue(.kind)
        trigger = c.fleetValue(.trigger)
        checkMode = c.fleetBool(.checkMode)
        limitHosts = c.fleetValue(.limitHosts)
        started = c.fleetValue(.started)
        ended = c.fleetValue(.ended)
        status = c.fleetValue(.status, default: "ok")
        currentTask = c.fleetValue(.currentTask)
        currentPlay = c.fleetValue(.currentPlay)
        hostsTotal = c.fleetValue(.hostsTotal, default: 0)
        hostsFailed = c.fleetValue(.hostsFailed, default: 0)
        hostsDone = c.fleetValue(.hostsDone, default: 0)
        diskWarn = c.fleetValue(.diskWarn, default: 0)
        freed = c.fleetValue(.freed, default: 0)
        packages = c.fleetValue(.packages, default: 0)
        hostsUpdated = c.fleetValue(.hostsUpdated, default: 0)
        containersUpdated = c.fleetValue(.containersUpdated, default: 0)
        dpkgRepaired = c.fleetValue(.dpkgRepaired, default: 0)
        inventoryTotal = c.fleetValue(.inventoryTotal)
        hosts = c.fleetList(.hosts)
        notifyErrors = c.fleetList(.notifyErrors)
    }
}

struct FleetOverview: Decodable {
    var now: Double?
    var hosts: [FleetHost]
    var problems: [FleetProblem]
    var running: FleetRun?
    var lastUpdate: FleetRun?
    var lastAny: FleetRun?
    var schedule: [FleetScheduleItem]
    var thresholds: FleetThresholds

    enum CodingKeys: String, CodingKey { case now, hosts, problems, running, lastUpdate, lastAny, schedule, thresholds }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        now = c.fleetValue(.now)
        hosts = c.fleetList(.hosts)
        problems = c.fleetList(.problems)
        running = c.fleetValue(.running)
        lastUpdate = c.fleetValue(.lastUpdate)
        lastAny = c.fleetValue(.lastAny)
        schedule = c.fleetList(.schedule)
        thresholds = c.fleetValue(.thresholds) ?? FleetThresholds()
    }
}

struct FleetRunsPage: Decodable {
    var runs: [FleetRun]
    enum CodingKeys: String, CodingKey { case runs }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runs = c.fleetList(.runs)
    }
}

struct FleetHostDetail: Decodable {
    var host: String
    var group: String?
    var ip: String?
    var history: [FleetHostResult]
    var thresholds: FleetThresholds

    enum CodingKeys: String, CodingKey { case host, group, ip, history, thresholds }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        host = c.fleetValue(.host, default: "?")
        group = c.fleetValue(.group)
        ip = c.fleetValue(.ip)
        history = c.fleetList(.history)
        thresholds = c.fleetValue(.thresholds) ?? FleetThresholds()
    }
}

/// De drie acties van de fleet-API: `POST /api/run/{actie}[/{server}]`.
enum FleetAction: String, Hashable {
    case update, disk, check
}
