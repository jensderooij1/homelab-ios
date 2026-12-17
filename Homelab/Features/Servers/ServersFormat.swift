import Observation
import SwiftUI

/// Weergavehulpjes, overgenomen uit de webversie (app/static/fleet/app.js).
enum FleetFormat {
    static let timeZone = TimeZone(identifier: "Europe/Amsterdam") ?? .current
    static let locale = Locale(identifier: "nl_NL")

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.locale = locale
        return c
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let secondsFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return f
    }()

    static func date(_ ts: Double) -> Date { Date(timeIntervalSince1970: ts) }

    /// "vandaag 14:05", "gisteren 14:05", "morgen 07:30", anders "di 15 dec 14:05".
    static func when(_ ts: Double?) -> String {
        guard let ts, ts > 0 else { return "—" }
        let d = date(ts)
        let cal = calendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: d)).day ?? 0
        let t = timeFormatter.string(from: d)
        switch days {
        case 0: return "vandaag \(t)"
        case -1: return "gisteren \(t)"
        case 1: return "morgen \(t)"
        default: return "\(dayFormatter.string(from: d)) \(t)"
        }
    }

    /// Alleen de dag (zonder tijd): "vandaag", "gisteren", "di 15 dec".
    static func day(_ ts: Double?) -> String {
        let w = when(ts)
        guard let space = w.lastIndex(of: " "), w != "—" else { return w }
        return String(w[..<space])
    }

    static func clock(_ ts: Double) -> String { timeFormatter.string(from: date(ts)) }
    static func clockSeconds(_ ts: Double) -> String { secondsFormatter.string(from: date(ts)) }

    /// "zojuist", "5 min geleden", "3 uur geleden", "gisteren", "4 dagen geleden", "nooit".
    static func ago(_ ts: Double?) -> String {
        guard let ts, ts > 0 else { return "nooit" }
        let s = Date().timeIntervalSince1970 - ts
        if s < 90 { return "zojuist" }
        if s < 3600 { return "\(Int((s / 60).rounded())) min geleden" }
        if s < 86_400 { return "\(Int((s / 3600).rounded())) uur geleden" }
        let d = Int((s / 86_400).rounded())
        return d == 1 ? "gisteren" : "\(d) dagen geleden"
    }

    /// "15,2 GB" of "290 MB" (binair, zoals de webversie).
    static func bytes(_ n: Int64?) -> String {
        guard let n, n != 0 else { return "0\u{00A0}MB" }
        let gb = Double(n) / 1_073_741_824
        if abs(gb) >= 1 {
            return "\(gb.formatted(.number.precision(.fractionLength(0...1)).locale(locale)))\u{00A0}GB"
        }
        return "\(Int((Double(n) / 1_048_576).rounded()).formatted(.number.locale(locale)))\u{00A0}MB"
    }

    /// "45 s", "3 min 12 s", "1 u 5 min".
    static func duration(_ a: Double?, _ b: Double?) -> String {
        guard let a, let b, a > 0, b > 0 else { return "" }
        let s = max(0, Int((b - a).rounded()))
        if s < 60 { return "\(s) s" }
        let m = s / 60
        if m < 60 { return "\(m) min" + (s % 60 != 0 ? " \(s % 60) s" : "") }
        return "\(m / 60) u \(m % 60) min"
    }

    static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        "\(n) \(n == 1 ? one : many)"
    }

    static func trigger(_ t: String?) -> String {
        let t = t ?? ""
        if t.hasPrefix("cron") { return "automatisch" }
        if t.hasPrefix("dashboard") { return "via dashboard" }
        if t.isEmpty || t == "handmatig" || t == "manual" { return "handmatig" }
        return "via webhook"
    }

    /// Schijftoon: groen/oranje/rood volgens de drempels, `nil` als onbekend.
    static func diskTone(_ pct: Int?, _ th: FleetThresholds) -> StatusKind? {
        guard let pct else { return nil }
        if pct >= th.crit { return .fail }
        if pct >= th.warn { return .warn }
        return .ok
    }

    // De inventaris gebruikt technische hostnamen (kleine letters); in de app tonen we nette namen
    // uit `/static/fleet/names.json` (FleetNames), anders woorden met een hoofdletter.
    static func hostName(_ h: String?) -> String {
        let h = h ?? ""
        if let n = FleetNames.shared.names[h] { return n }
        return h.split(separator: "-").map { w in w.prefix(1).uppercased() + w.dropFirst() }.joined(separator: " ")
    }

    /// Kortere naam voor de kleine serverkaarten (zodat alle titels op één regel passen zonder te krimpen).
    static func shortName(_ h: String?) -> String {
        if let h, let n = FleetNames.shared.short[h] { return n }
        return hostName(h)
    }

    static func runTarget(_ limitHosts: String?) -> String {
        (limitHosts ?? "").split(separator: ",").map(String.init)
            .filter { !$0.isEmpty && $0 != "localhost" }.map(hostName).joined(separator: ", ")
    }

    static func runLabel(kind: String?, trigger: String?, checkMode: Bool, limitHosts: String?, playbook: String?) -> String {
        let target = runTarget(limitHosts)
        if !target.isEmpty && !checkMode { return "\(kind == "disk" ? "Schijfcontrole" : "Update") · \(target)" }
        if checkMode { return "Proefdraai" }
        if kind == "disk" { return "Schijfcontrole" }
        if kind == "update" { return (trigger ?? "").hasPrefix("cron") ? "Wekelijkse update" : "Update-ronde" }
        return playbook ?? "Run"
    }

    static let updateSymbol = "arrow.down.to.line"
    static let diskSymbol = "internaldrive"
    static let checkSymbol = "magnifyingglass"
    static let serverSymbol = "server.rack"
    static let busySymbol = "arrow.triangle.2.circlepath"
    static let failSymbol = "xmark"

    /// Icoon + kleur van een run, zoals runIcon() in de webversie.
    static func runIcon(status: String, failed: Bool, kind: String?, checkMode: Bool) -> (symbol: String, color: Color) {
        let disk = kind == "disk"
        if status == "running" { return (busySymbol, .blue) }
        if status == "problems" || failed { return (disk ? diskSymbol : updateSymbol, .red) }
        if status == "interrupted" { return (failSymbol, .gray) }
        if checkMode { return (checkSymbol, .indigo) }
        return disk ? (diskSymbol, .indigo) : (updateSymbol, .green)
    }
}

extension FleetRun {
    var label: String {
        FleetFormat.runLabel(kind: kind, trigger: trigger, checkMode: checkMode, limitHosts: limitHosts, playbook: playbook)
    }

    var icon: (symbol: String, color: Color) {
        FleetFormat.runIcon(status: status, failed: hostsFailed > 0, kind: kind, checkMode: checkMode)
    }

    /// Statuspil: Bezig / Afgebroken / n problemen / Alles goed.
    var pill: (text: String, kind: StatusKind) {
        if isRunning { return ("Bezig", .info) }
        if status == "interrupted" { return ("Afgebroken", .neutral) }
        let n = hostsFailed + diskWarn
        if n > 0 { return (FleetFormat.plural(n, "probleem", "problemen"), .fail) }
        return ("Alles goed", .ok)
    }

    /// "3 min 12 s · 17 pakketten · 2 containers" (tweede regel in de geschiedenis).
    var detailBits: [String] {
        var bits: [String] = []
        if !isRunning { bits.append(FleetFormat.duration(started, ended)) }
        if kind == "update" && packages > 0 { bits.append(FleetFormat.plural(packages, "pakket", "pakketten")) }
        if containersUpdated > 0 { bits.append(FleetFormat.plural(containersUpdated, "container", "containers")) }
        if freed > 50 * 1_048_576 { bits.append("\(FleetFormat.bytes(freed)) opgeruimd") }
        return bits.filter { !$0.isEmpty }
    }
}

extension FleetHostResult {
    var isProblem: Bool { status == "failed" || status == "unreachable" }

    var runLabel: String {
        FleetFormat.runLabel(kind: kind, trigger: trigger, checkMode: checkMode, limitHosts: nil, playbook: nil)
    }
}

/// Afgerond vierkant icoon in de stijl van Instellingen.
struct FleetIconTile: View {
    let symbol: String
    let color: Color
    var spinning = false
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .symbolEffect(.rotate, options: .repeat(.continuous), isActive: spinning)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: DS.iconTileRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Eenvoudige regelafbrekende layout voor chips.
struct FleetFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}

/// Kleine pil met tekst (pakket- of containernaam).
struct FleetChip: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption.monospaced())
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(tint == .secondary ? Color.primary : tint)
            .background((tint == .secondary ? Color.secondary : tint).opacity(0.13), in: Capsule())
    }
}

/// Rode foutblok met titel en (selecteerbare) monospaced melding.
struct FleetErrorBox: View {
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.red)
            if !message.isEmpty {
                Text(message)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Blauwe notitie (bijv. proefdraai, dpkg hersteld).
struct FleetNote: View {
    let text: String
    var systemImage = "info.circle.fill"

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}


/// Nette namen voor hosts: `/static/fleet/names.json` (`{"names": {host: naam}, "short": {host: kort}}`),
/// op het toestel bewaard. Niet aan een actor gebonden zodat `FleetFormat` hem synchroon kan lezen;
/// alleen de main actor schrijft.
@Observable
final class FleetNames: @unchecked Sendable {
    static let shared = FleetNames()
    static let path = "/static/fleet/names.json"

    private(set) var names: [String: String] = [:]
    private(set) var short: [String: String] = [:]
    @ObservationIgnored private var loaded = false

    private struct File: Decodable {
        var names: [String: String]?
        var short: [String: String]?
    }

    init() {
        if let data = RemoteCache.read(Self.path) { apply(data) }
    }

    private func apply(_ data: Data) {
        guard let f = try? JSONDecoder().decode(File.self, from: data) else { return }
        names = f.names ?? [:]
        short = f.short ?? [:]
    }

    /// Eén keer per sessie vernieuwen; bij een fout blijven de bewaarde namen staan.
    @MainActor
    func load(api: APIClient) async {
        guard !loaded else { return }
        guard let result = try? await api.fetch(.get, Self.path) else { return }
        loaded = true
        RemoteCache.write(result.0, for: Self.path)
        WidgetBridge.fleetNames(result.0)
        apply(result.0)
    }
}
