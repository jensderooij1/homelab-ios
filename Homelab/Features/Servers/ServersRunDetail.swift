import SwiftUI

/// Sheet met één run (vanuit het overzicht of de geschiedenis).
struct FleetRunSheet: View {
    let runID: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            FleetRunDetailView(runID: runID)
                .sheetToolbar(cancel: { dismiss() })
        }
    }
}

/// Details van een run: kerncijfers, live voortgang + log (zolang hij loopt), en per server
/// wat er gebeurd is. Ververst elke 3 s zolang de run bezig is.
struct FleetRunDetailView: View {
    let runID: Int
    @Environment(APIClient.self) private var api
    @Environment(ServersStore.self) private var store
    @State private var state: Loadable<FleetRun> = .idle
    @State private var expanded: Set<String> = []

    var body: some View {
        LoadableView(state, retry: load) { run in
            content(run)
        }
        .navigationTitle(state.value?.label ?? "Run")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: runID) { await poll() }
        .refreshable { await load() }
    }

    private func load() async {
        state.beginLoading()
        do {
            let run: FleetRun = try await api.get("/api/fleet/runs/\(runID)", decoder: FleetAPI.decoder)
            let wasRunning = state.value?.isRunning == true
            state = .loaded(run)
            if wasRunning && !run.isRunning {
                // net klaar
                if run.hostsFailed > 0 { Haptics.warning() } else { Haptics.success() }
                store.showToast(run.hostsFailed > 0
                    ? "\(run.label) klaar: \(FleetFormat.plural(run.hostsFailed, "server mislukt", "servers mislukt"))"
                    : "\(run.label) klaar")
                store.pollGeneration += 1
            }
        } catch {
            state.fail(error)
        }
    }

    private func poll() async {
        while !Task.isCancelled {
            await load()
            guard state.value?.isRunning == true || state.value == nil && state.error == nil else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
        }
    }

    @ViewBuilder
    private func content(_ r: FleetRun) -> some View {
        let th = store.thresholds
        List {
            Section {
                MetricGrid(tiles(r, th)).metricGridRow()
            } header: {
                Text(subtitle(r))
            }

            if r.checkMode {
                Section {
                    Label("Proefdraai: er is niets echt veranderd, dit laat zien wat een update zou doen.",
                          systemImage: FleetFormat.checkSymbol)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if r.isRunning {
                Section("Live") {
                    FleetLiveProgress(run: r, inventoryTotal: store.running?.id == r.id ? store.running?.inventoryTotal : nil)
                    FleetLiveLog(events: allEvents(r))
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                }
            }

            Section("Servers") {
                if r.hosts.isEmpty {
                    Text("Nog geen servers in deze run.").foregroundStyle(.secondary)
                }
                ForEach(r.hosts) { h in
                    DisclosureGroup(isExpanded: binding(for: h.host, single: r.hosts.count == 1)) {
                        FleetHostResultDetail(result: h, th: th)
                            .padding(.vertical, 6)
                    } label: {
                        hostLabel(h, run: r, th: th)
                    }
                }
            }

            if !r.notifyErrors.isEmpty {
                Section {
                    FleetErrorBox(title: "Melding versturen mislukt",
                                  message: r.notifyErrors.map(\.msg).joined(separator: "\n"))
                        .metricGridRow()
                }
            }

            let events = allEvents(r)
            if !events.isEmpty {
                Section {
                    NavigationLink {
                        FleetLogView(title: r.label, events: events)
                    } label: {
                        Label("Logboek (\(FleetFormat.plural(events.count, "stap", "stappen")))", systemImage: "text.alignleft")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .animation(.smooth, value: r)
    }

    private func binding(for host: String, single: Bool) -> Binding<Bool> {
        Binding(
            get: { single ? !expanded.contains(host) : expanded.contains(host) },
            set: { open in
                // bij één server staat hij standaard open; `expanded` houdt dan juist de dichtgeklapte bij
                if open != single { expanded.insert(host) } else { expanded.remove(host) }
            })
    }

    private func allEvents(_ r: FleetRun) -> [FleetEvent] {
        (r.hosts.flatMap(\.events) + r.notifyErrors).sorted { $0.ts < $1.ts }
    }

    private func subtitle(_ r: FleetRun) -> String {
        var s = "\(FleetFormat.when(r.started)) · \(FleetFormat.trigger(r.trigger))"
        if r.ended != nil { s += " · \(FleetFormat.duration(r.started, r.ended))" }
        else if r.isRunning { s += " · bezig" }
        return s
    }

    private func tiles(_ r: FleetRun, _ th: FleetThresholds) -> [MetricTile] {
        var t = [MetricTile("\(r.hostsTotal - r.hostsFailed)/\(r.hostsTotal)", label: "servers gelukt",
                            tint: r.hostsFailed > 0 ? .red : .green)]
        if r.kind == "update" {
            t.append(MetricTile("\(r.packages)", label: r.packages == 1 ? "pakket bijgewerkt" : "pakketten bijgewerkt"))
            t.append(MetricTile("\(r.containersUpdated)", label: "containers vernieuwd"))
        }
        t.append(MetricTile(FleetFormat.bytes(r.freed), label: "opgeruimd"))
        if r.diskWarn > 0 { t.append(MetricTile("\(r.diskWarn)", label: "boven \(th.warn)% schijf", tint: .orange)) }
        return t
    }

    private func hostLabel(_ h: FleetHostResult, run r: FleetRun, th: FleetThresholds) -> some View {
        let icon: (String, Color) = {
            switch h.status {
            case "ok":
                let tone = FleetFormat.diskTone(h.pctEnd, th)
                return tone == nil || tone == .ok ? (FleetFormat.serverSymbol, .green) : (FleetFormat.diskSymbol, .orange)
            case "running": return (FleetFormat.serverSymbol, .blue)
            case "interrupted": return (FleetFormat.failSymbol, .gray)
            default: return (FleetFormat.failSymbol, .red)
            }
        }()
        return HStack(spacing: 12) {
            FleetIconTile(symbol: icon.0, color: icon.1)
            VStack(alignment: .leading, spacing: 2) {
                Text(FleetFormat.hostName(h.host)).font(.body.weight(.medium))
                Text(hostSub(h, run: r)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            if h.status == "running" { Spacer(minLength: 8); ProgressView() }
        }
    }

    private func hostSub(_ h: FleetHostResult, run r: FleetRun) -> String {
        switch h.status {
        case "unreachable": return "Onbereikbaar"
        case "failed": return "Mislukt: \(h.errors.first?.task ?? "onbekende stap")"
        case "running": return "Bezig…"
        case "interrupted": return "Afgebroken"
        default: break
        }
        var b: [String] = []
        if let p = h.pctEnd { b.append("schijf \(p)%") }
        if r.kind == "update" { b.append(h.packageCount > 0 ? FleetFormat.plural(h.packageCount, "pakket", "pakketten") : "up-to-date") }
        if h.containersUpdated > 0 { b.append(FleetFormat.plural(h.containersUpdated, "container", "containers")) }
        if h.freed > 50 * 1_048_576 { b.append("\(FleetFormat.bytes(h.freed)) opgeruimd") }
        return b.joined(separator: " · ")
    }
}

/// Voortgangsbalk + huidige stap van een lopende run.
private struct FleetLiveProgress: View {
    let run: FleetRun
    let inventoryTotal: Int?

    var body: some View {
        let total = max(inventoryTotal ?? 0, run.hostsTotal, 1)
        let done = run.hosts.filter { $0.status != "running" }.count
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: FleetFormat.busySymbol)
                    .symbolEffect(.rotate, options: .repeat(.continuous))
                    .foregroundStyle(.blue)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text("Bezig · \(FleetFormat.duration(run.started, ctx.date.timeIntervalSince1970))")
                        .monospacedDigit()
                }
                Spacer()
                Text("\(done)/\(total) servers").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.medium))
            ProgressView(value: max(0.04, Double(done) / Double(total)))
                .tint(.blue)
            if let play = run.currentPlay, !play.isEmpty {
                Text(play).font(.footnote.weight(.semibold))
            }
            if let task = run.currentTask, !task.isEmpty {
                Text(task).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .animation(.smooth, value: done)
    }
}

/// Live log: laatste stappen in een monospaced venster dat automatisch naar onderen scrolt.
private struct FleetLiveLog: View {
    let events: [FleetEvent]

    var body: some View {
        let lines = Array(events.suffix(300).enumerated())
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if lines.isEmpty {
                        Text("Wachten op de eerste stap…").foregroundStyle(.secondary)
                    }
                    ForEach(lines, id: \.offset) { i, e in
                        FleetLogLine(event: e).id(i)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 260)
            .background(Color(.systemBackground).opacity(0.6))
            .defaultScrollAnchor(.bottom)
            .onChange(of: events.count) {
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(lines.count - 1, anchor: .bottom) }
            }
        }
    }
}

/// Eén logregel: tijd, server, status, stap (+ duur, + melding bij fout).
struct FleetLogLine: View {
    let event: FleetEvent

    private var color: Color {
        switch event.status {
        case "failed", "unreachable": .red
        case "changed": .orange
        case "ignored": .gray
        default: .green
        }
    }

    private var statusText: String {
        switch event.status {
        case "failed": "FOUT"
        case "unreachable": "ONBR"
        case "changed": "GEWZ"
        case "ignored": "NEGR"
        default: "OK  "
        }
    }

    var body: some View {
        // Tijd, status en server als vaste kolom; de stap loopt eronder door met een hangend inspringen.
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(Text(FleetFormat.clockSeconds(event.ts)).foregroundStyle(.secondary)) \(Text(statusText).foregroundStyle(color).bold()) \(Text(event.host).foregroundStyle(.blue))")
                .fixedSize()
            VStack(alignment: .leading, spacing: 1) {
                Text("\(event.task)\(event.duration >= 1 ? Text(" (\(Int(event.duration.rounded())) s)").foregroundStyle(.secondary) : Text(""))")
                if !event.msg.isEmpty && (event.status == "failed" || event.status == "unreachable") {
                    Text(event.msg).foregroundStyle(.red)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.caption2.monospaced())
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Volledig logboek van een run, doorzoekbaar en deelbaar.
struct FleetLogView: View {
    let title: String
    let events: [FleetEvent]
    @State private var query = ""
    @State private var onlyProblems = false

    private var filtered: [FleetEvent] {
        events.filter { e in
            (!onlyProblems || ["failed", "unreachable", "ignored"].contains(e.status)) &&
            (query.isEmpty || e.task.localizedCaseInsensitiveContains(query) || e.host.localizedCaseInsensitiveContains(query)
             || FleetFormat.hostName(e.host).localizedCaseInsensitiveContains(query) || e.msg.localizedCaseInsensitiveContains(query))
        }
    }

    private var plainText: String {
        events.map { e in
            var s = "\(FleetFormat.clockSeconds(e.ts)) [\(e.status)] \(e.host) \(e.task)"
            if e.duration >= 1 { s += " (\(Int(e.duration.rounded())) s)" }
            if !e.msg.isEmpty { s += "\n    \(e.msg)" }
            return s
        }.joined(separator: "\n")
    }

    var body: some View {
        let items = Array(filtered.enumerated())
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 3) {
                ForEach(items, id: \.offset) { _, e in FleetLogLine(event: e) }
                if items.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Logboek")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Zoek in stappen")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    onlyProblems.toggle()
                    Haptics.selection()
                } label: {
                    Label("Alleen fouten", systemImage: onlyProblems
                          ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                ShareLink(item: plainText, subject: Text(title)) {
                    Label("Deel", systemImage: "square.and.arrow.up")
                }
            }
        }
    }
}

/// Wat er op één server gebeurde (zoals hostDetailBlock() in de webversie).
struct FleetHostResultDetail: View {
    let result: FleetHostResult
    let th: FleetThresholds
    @State private var showSteps = false

    var body: some View {
        let h = result
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(h.errors.enumerated()), id: \.offset) { _, e in
                FleetErrorBox(title: "\(e.status == "unreachable" ? "Onbereikbaar" : "Mislukt"): \(e.task)",
                              message: e.msg.isEmpty ? "Geen foutmelding" : e.msg)
            }
            if let size = h.size, size > 0 {
                disk(h, size: size)
            }
            if h.dpkgRepaired {
                FleetNote(text: "Een eerder afgebroken installatie (dpkg) is automatisch hersteld.", systemImage: "bandage.fill")
            }
            if !h.allPackages.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(Text(FleetFormat.plural(h.packageCount, "pakket", "pakketten")).bold()) bijgewerkt")
                        .font(.subheadline)
                    FleetFlowLayout { ForEach(h.allPackages, id: \.self) { FleetChip(text: $0) } }
                }
            }
            let stacks = h.containers.filter { !$0.updated.isEmpty || $0.failed }
            if !stacks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Containers vernieuwd").font(.subheadline.weight(.semibold))
                    FleetFlowLayout {
                        ForEach(stacks.flatMap(\.updated), id: \.self) { FleetChip(text: $0, tint: .blue) }
                    }
                    ForEach(stacks.filter(\.failed), id: \.stack) { c in
                        FleetErrorBox(title: "Stack \(c.stack) kon niet starten", message: c.error)
                    }
                }
            }
            if !h.pullFailures.isEmpty {
                Text("Image ophalen mislukt voor: \(Text(h.pullFailures.map(\.stack).joined(separator: ", ")).bold()) (draait gewoon door op de oude versie)")
                    .font(.subheadline)
            }
            if h.allPackages.isEmpty && h.errors.isEmpty && h.aptChanged == 0
                && h.events.contains(where: { $0.task.hasPrefix("Apt update") }) {
                Label("Systeem was al up-to-date.", systemImage: "checkmark.seal")
                    .font(.subheadline)
                    .foregroundStyle(.green)
            }
            if !h.events.isEmpty {
                DisclosureGroup("Alle \(h.events.count) stappen tonen", isExpanded: $showSteps) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(h.events.enumerated()), id: \.offset) { _, e in
                            HStack(spacing: 8) {
                                Circle().fill(stepColor(e.status)).frame(width: 7, height: 7)
                                Text(e.task).frame(maxWidth: .infinity, alignment: .leading)
                                if e.duration >= 1 {
                                    Text("\(Int(e.duration.rounded())) s").monospacedDigit().foregroundStyle(.secondary)
                                }
                            }
                            .font(.caption)
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.subheadline)
            }
            if h.errors.isEmpty && h.size == nil && h.allPackages.isEmpty && h.events.isEmpty {
                Text("Geen details.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func stepColor(_ s: String) -> Color {
        switch s {
        case "failed", "unreachable": .red
        case "changed": .orange
        case "ignored", "skipped": .gray
        default: .green
        }
    }

    @ViewBuilder
    private func disk(_ h: FleetHostResult, size: Int64) -> some View {
        let tone = FleetFormat.diskTone(h.pctEnd, th)
        let end = Double(h.usedEnd ?? 0) / Double(size)
        let before = Double(max(h.usedStart ?? 0, h.usedEnd ?? 0)) / Double(size)
        VStack(alignment: .leading, spacing: 6) {
            Text(diskLine(h, size: size)).font(.subheadline)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.tertiarySystemFill))
                    Capsule().fill(Color.secondary.opacity(0.35)).frame(width: geo.size.width * min(1, before))
                    Capsule().fill((tone ?? .ok).color).frame(width: geo.size.width * min(1, end))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
    }

    private func diskLine(_ h: FleetHostResult, size: Int64) -> AttributedString {
        var s = AttributedString("Schijf ")
        var pct = AttributedString("\(h.pctStart.map(String.init) ?? "?")% → \(h.pctEnd.map(String.init) ?? "?")%")
        pct.font = .subheadline.bold()
        s += pct
        s += AttributedString(" · \(FleetFormat.bytes(h.usedEnd)) van \(FleetFormat.bytes(size))")
        if h.freed > 1_048_576 {
            s += AttributedString(" · ")
            var f = AttributedString(FleetFormat.bytes(h.freed))
            f.font = .subheadline.bold()
            s += f
            s += AttributedString(" opgeruimd")
        }
        return s
    }
}
