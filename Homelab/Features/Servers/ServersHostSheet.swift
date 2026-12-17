import SwiftUI
import Charts

/// Sheet met één server: acties, kerncijfers, schijfgrafiek en geschiedenis (5 + "Meer laden" +10).
struct FleetHostSheet: View {
    let host: String
    @Environment(APIClient.self) private var api
    @Environment(ServersStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var state: Loadable<FleetHostDetail> = .idle
    @State private var shown = 5
    @State private var confirm: FleetConfirm?

    var body: some View {
        NavigationStack {
            LoadableView(state, retry: load) { d in
                content(d)
            }
            .navigationTitle(FleetFormat.hostName(host))
            .navigationBarTitleDisplayMode(.inline)
            .sheetToolbar(cancel: { dismiss() })
            .navigationDestination(for: FleetRunRef.self) { ref in
                FleetRunDetailView(runID: ref.id)
            }
            .refreshable { await load() }
            .task { await load() }
            .onChange(of: store.refreshStamp) { Task { await load() } }
        }
        .sheet(item: $confirm) { c in
            FleetConfirmSheet(confirm: c).environment(store)
        }
        .fleetToast(store)
    }

    private func load() async {
        state.beginLoading()
        do {
            let path = "/api/fleet/hosts/" + (host.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? host)
            state = .loaded(try await api.get(path, decoder: FleetAPI.decoder))
        } catch {
            state.fail(error)
        }
    }

    @ViewBuilder
    private func content(_ d: FleetHostDetail) -> some View {
        let th = d.thresholds
        let busy = store.isBusy
        let hist = Array(d.history.filter { $0.runStatus != "running" }.prefix(40))
        List {
            Section {
            } header: {
                // Knoppen in de header, niet in een lijstrij (zie ActionButtonRow: grijze band in light mode).
                VStack(alignment: .leading, spacing: 10) {
                    Text(subtitle(d))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                    ActionButtonRow(stacked: true) {
                        ActionButton("Bijwerken", systemImage: FleetFormat.updateSymbol, prominent: true) {
                            confirm = FleetConfirm(action: .update, host: d.host)
                        }
                        .disabled(busy)
                        ActionButton("Schijfcontrole", systemImage: FleetFormat.diskSymbol) {
                            confirm = FleetConfirm(action: .disk, host: d.host)
                        }
                        .disabled(busy)
                        if let ip = d.ip, !ip.isEmpty {
                            ActionButton("Kopieer IP", systemImage: "doc.on.doc") {
                                UIPasteboard.general.string = ip
                                Haptics.success()
                                store.showToast("IP-adres \(ip) gekopieerd")
                            }
                        }
                    }
                }
                .actionRowHeader()
            } footer: {
                if busy {
                    Text("Er draait nu een run; de knoppen werken weer zodra die klaar is.")
                }
            }

            Section {
                MetricGrid(tiles(d, th)).metricGridRow()
            }

            Section("Schijfgebruik na elke run") {
                FleetDiskChart(history: d.history.filter { !$0.checkMode }, th: th)
                    .padding(.vertical, 8)
            }

            Section("Geschiedenis") {
                if hist.isEmpty {
                    Text("Nog geen runs voor deze server.").foregroundStyle(.secondary)
                }
                ForEach(hist.prefix(shown)) { x in
                    NavigationLink(value: FleetRunRef(id: x.runId)) {
                        historyRow(x, th: th)
                    }
                    .accessibilityIdentifier("hostrun-\(x.runId)")
                }
                if hist.count > shown {
                    Button("Meer laden") {
                        withAnimation(.smooth) { shown += 10 }
                        Haptics.selection()
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func subtitle(_ d: FleetHostDetail) -> String {
        var s = d.group == "docker" ? "Docker-host" : "Systeem-host"
        if let ip = d.ip, !ip.isEmpty { s += " · \(ip)" }
        if host != FleetFormat.hostName(host) { s += " · \(host)" }
        return s
    }

    private func tiles(_ d: FleetHostDetail, _ th: FleetThresholds) -> [MetricTile] {
        let h0 = d.history.first { !$0.checkMode && $0.pctEnd != nil }
        let lastUpd = d.history.first { $0.kind == "update" && !$0.checkMode && $0.runStatus != "running" }
        let since = Date().timeIntervalSince1970 - 30 * 86_400
        let freed30 = d.history.filter { ($0.started ?? 0) > since }.reduce(Int64(0)) { $0 + $1.freed }
        let tone = FleetFormat.diskTone(h0?.pctEnd, th)
        return [
            MetricTile(h0?.pctEnd.map { "\($0)%" } ?? "–", label: "schijf vol", tint: tone?.color),
            MetricTile(h0.map { FleetFormat.bytes($0.usedEnd) } ?? "–",
                       label: h0.map { "gebruikt van \(FleetFormat.bytes($0.size))" } ?? "gebruikt"),
            MetricTile(lastUpd.map { FleetFormat.day($0.started) } ?? "–", label: "laatst bijgewerkt"),
            MetricTile(FleetFormat.bytes(freed30), label: "opgeruimd in 30 dagen"),
        ]
    }

    private func historyRow(_ x: FleetHostResult, th: FleetThresholds) -> some View {
        let status: String = x.status == "ok"
            ? (FleetFormat.diskTone(x.pctEnd, th) == .ok || x.pctEnd == nil ? "ok" : "problems")
            : x.status == "interrupted" ? "interrupted" : "problems"
        let icon = FleetFormat.runIcon(status: status, failed: x.isProblem, kind: x.kind, checkMode: x.checkMode)
        var b: [String] = []
        if let end = x.pctEnd {
            if let start = x.pctStart, start != end { b.append("schijf \(start)% → \(end)%") } else { b.append("schijf \(end)%") }
        }
        if x.kind == "update" && !x.checkMode {
            b.append(x.packageCount > 0 ? FleetFormat.plural(x.packageCount, "pakket", "pakketten") : "up-to-date")
        }
        if x.containersUpdated > 0 { b.append(FleetFormat.plural(x.containersUpdated, "container", "containers")) }
        if x.status == "unreachable" { b.insert("onbereikbaar", at: 0) }
        if x.status == "failed" { b.insert("mislukt", at: 0) }
        return HStack(spacing: 12) {
            FleetIconTile(symbol: icon.symbol, color: icon.color)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(x.runLabel).font(.body.weight(.medium)).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(FleetFormat.when(x.started))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .layoutPriority(1)
                }
                Text(b.isEmpty ? "geen details" : b.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

struct FleetRunRef: Hashable {
    let id: Int
}

/// Schijfgebruik over tijd (na elke run), met de waarschuwingsgrens en "vóór opruimen"-streepjes.
/// Tik of sleep over de grafiek voor de waarde op dat moment.
struct FleetDiskChart: View {
    let history: [FleetHostResult]
    let th: FleetThresholds
    @State private var selected: Date?

    private struct Point: Identifiable {
        let date: Date
        let pct: Int
        let pre: Int?
        var id: Date { date }
    }

    private var points: [Point] {
        history.compactMap { x -> Point? in
            guard let end = x.pctEnd, let t = x.started else { return nil }
            return Point(date: FleetFormat.date(t), pct: end, pre: x.pctStart)
        }
        .sorted { $0.date < $1.date }
    }

    var body: some View {
        let pts = points
        if pts.count < 2 {
            Text("Nog te weinig metingen voor een grafiek. Elke dag om 07:30 komt er één bij.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            let sel = selected.flatMap { s in pts.min { abs($0.date.timeIntervalSince(s)) < abs($1.date.timeIntervalSince(s)) } }
            Chart {
                ForEach(pts) { p in
                    AreaMark(x: .value("Datum", p.date), y: .value("Schijf", p.pct))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(.linearGradient(colors: [Color.accentColor.opacity(0.3), Color.accentColor.opacity(0)],
                                                         startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Datum", p.date), y: .value("Schijf", p.pct))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineJoin: .round))
                        .foregroundStyle(Color.accentColor)
                }
                ForEach(pts.filter { ($0.pre ?? 0) > $0.pct }) { p in
                    RuleMark(x: .value("Datum", p.date), yStart: .value("Vóór", p.pre ?? p.pct), yEnd: .value("Na", p.pct))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .foregroundStyle(.secondary)
                }
                RuleMark(y: .value("Grens", th.warn))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(.orange)
                    .annotation(position: .top, alignment: .trailing) {
                        Text("grens \(th.warn)%").font(.caption2).foregroundStyle(.orange)
                    }
                if let sel {
                    RuleMark(x: .value("Datum", sel.date))
                        .foregroundStyle(.secondary.opacity(0.4))
                        .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            VStack(spacing: 1) {
                                Text("\(sel.pct)%").font(.subheadline.weight(.bold)).monospacedDigit()
                                Text(FleetFormat.when(sel.date.timeIntervalSince1970)).font(.caption2)
                                if let pre = sel.pre, pre != sel.pct {
                                    Text("vóór opruimen \(pre)%").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    PointMark(x: .value("Datum", sel.date), y: .value("Schijf", sel.pct))
                        .symbolSize(50)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) { v in
                    AxisGridLine()
                    AxisValueLabel { if let i = v.as(Int.self) { Text("\(i)") } }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine()
                    AxisValueLabel(centered: false) {
                        if let date = v.as(Date.self) {
                            Text(date.formatted(.dateTime.day().month(.abbreviated).locale(FleetFormat.locale)))
                        }
                    }
                }
            }
            .chartXSelection(value: $selected)
            .environment(\.locale, FleetFormat.locale)
            .frame(height: 200)
            .sensoryFeedback(.selection, trigger: sel?.date)
            .accessibilityLabel("Schijfgebruik over tijd, laatste meting \(pts.last?.pct ?? 0) procent")
        }
    }
}

/// Bevestiging vóór het starten van een actie, met uitleg (zoals de webversie).
/// Eén hoofdactie: het ✓ in de toolbar (geen extra knop onderin).
struct FleetConfirmSheet: View {
    let confirm: FleetConfirm
    @Environment(APIClient.self) private var api
    @Environment(ServersStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var starting = false

    private struct Spec {
        let title: String
        let button: String
        let text: String
        let list: [String]
        let symbol: String
    }

    private var spec: Spec {
        if let h = confirm.host {
            let name = FleetFormat.hostName(h)
            switch confirm.action {
            case .disk:
                return Spec(title: "Schijfcontrole \(name)?", button: "Controleren",
                            text: "Ruimt op \(name) de apt-cache, logs en oude Docker-cache op en meet daarna hoe vol de schijf is.",
                            list: ["Niets wordt herstart", "Duurt een halve minuut", "Alleen een melding als er iets mis is"],
                            symbol: FleetFormat.diskSymbol)
            default:
                let docker = store.host(h)?.isDocker == true
                return Spec(title: "\(name) bijwerken?", button: "Bijwerken",
                            text: "Alleen \(name) wordt bijgewerkt: opruimen, systeem-updates\(docker ? ", Docker-containers" : "") en opnieuw opruimen.",
                            list: ["Alleen deze server, de rest blijft ongemoeid", "Containers op deze server herstarten mogelijk kort",
                                   "Duurt meestal 1–5 minuten", "Je krijgt een melding als het klaar is"],
                            symbol: FleetFormat.updateSymbol)
            }
        }
        switch confirm.action {
        case .update:
            return Spec(title: "Alles nu bijwerken?", button: "Bijwerken",
                        text: "Alle servers worden bijgewerkt: eerst opruimen, dan systeem-updates, dan Docker-containers, en tot slot opnieuw opruimen.",
                        list: ["Containers herstarten kort", "Duurt meestal 10–20 minuten", "Je krijgt een melding als het klaar is"],
                        symbol: FleetFormat.updateSymbol)
        case .disk:
            return Spec(title: "Schijfcontrole starten?", button: "Controleren",
                        text: "Ruimt op alle servers de apt-cache, logs en oude Docker-cache op en meet daarna hoe vol elke schijf is.",
                        list: ["Niets wordt herstart", "Duurt ongeveer 1–2 minuten", "Alleen een melding als er iets mis is"],
                        symbol: FleetFormat.diskSymbol)
        case .check:
            return Spec(title: "Proefdraai starten?", button: "Proefdraai",
                        text: "Doet alsof er bijgewerkt wordt, maar verandert niets. Handig om te zien wat er klaarstaat.",
                        list: ["Niets wordt geïnstalleerd of herstart", "Duurt een paar minuten"],
                        symbol: FleetFormat.checkSymbol)
        }
    }

    var body: some View {
        let s = spec
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: s.symbol)
                        .font(.title.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(Color.accentColor.gradient, in: Circle())
                        .frame(maxWidth: .infinity)
                    Text(s.text).font(.body)
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(s.list, id: \.self) { item in
                            Label(item, systemImage: "checkmark.circle.fill")
                                .symbolRenderingMode(.hierarchical)
                                .font(.subheadline)
                        }
                    }
                    if store.isBusy && !starting {
                        Label("Er draait al een run. Wacht tot die klaar is.", systemImage: "hourglass")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .navigationTitle(s.title)
            .navigationBarTitleDisplayMode(.inline)
            .scrollBounceBehavior(.basedOnSize)
            .sheetToolbar(cancel: { dismiss() })
            .toolbar {
                // Zelfde ✓ als .sheetToolbar, maar met de echte actienaam voor VoiceOver ("Bijwerken" i.p.v. "Bewaar").
                ToolbarItem(placement: .confirmationAction) {
                    Button(s.button, systemImage: "checkmark", action: go)
                        .disabled(starting || store.isBusy)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func go() {
        guard !starting else { return }
        starting = true
        Task {
            dismiss()
            await store.start(confirm, api: api)
        }
    }
}
