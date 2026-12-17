import SwiftUI

/// Servers-tab: updates en opslag van alle servers uit de fleet-inventaris, via /api/fleet/*.
/// Overzicht (status, acties, problemen, serverkaarten met schijfgebruik) en geschiedenis;
/// details van een run of server in een sheet. Ververst elke minuut, elke 4 s zolang er een run loopt.
struct ServersView: View {
    @Environment(APIClient.self) private var api
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @State private var store = ServersStore()
    @State private var confirm: FleetConfirm?

    var body: some View {
        NavigationStack {
            LoadableView(store.overview, retry: { await store.load(api) }) { ov in
                FleetOverviewList(ov: ov, confirm: $confirm)
            }
            .navigationTitle("Servers")
            .accountToolbar()
            .refreshable { await store.load(api) }
            .task(id: store.pollGeneration) { await poll() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { store.pollGeneration += 1 }
            }
            .onChange(of: router.pendingLink, initial: true) { _, link in
                guard case .host(let name)? = link else { return }
                router.pendingLink = nil
                confirm = nil
                store.sheet = .host(name)
            }
        }
        .environment(store)
        .fleetToast(store)
        .sheet(item: $confirm) { c in
            FleetConfirmSheet(confirm: c)
                .environment(store)
        }
        .sheet(item: $store.sheet) { sheet in
            Group {
                switch sheet {
                case .run(let id): FleetRunSheet(runID: id)
                case .host(let name): FleetHostSheet(host: name)
                }
            }
            .environment(store)
        }
    }

    private func poll() async {
        while !Task.isCancelled {
            await store.load(api)
            let fast = store.running != nil || store.busyAction != nil
            do { try await Task.sleep(for: .seconds(fast ? 4 : 60)) } catch { return }
        }
    }
}

// MARK: - Overzicht

private struct FleetOverviewList: View {
    let ov: FleetOverview
    @Binding var confirm: FleetConfirm?
    @Environment(ServersStore.self) private var store
    @Environment(APIClient.self) private var api

    var body: some View {
        List {
            Section {
                FleetHero(ov: ov)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if let r = ov.running { store.sheet = .run(r.id) }
                    }
                    .listRowBackground(FleetHeroBackground(tone: heroTone))
            }

            ActionButtonSection(stacked: true) {
                actions
            } footer: {
                if store.isBusy {
                    Text("Er draait nu een run; de knoppen werken weer zodra die klaar is.")
                }
            }

            if !ov.problems.isEmpty {
                Section("Aandacht nodig") {
                    ForEach(ov.problems) { p in problemRow(p) }
                }
            }

            Section {
                FleetHostGrid(ov: ov, confirm: $confirm)
                    .metricGridRow()
            } header: {
                Text("Servers")
            } footer: {
                Text("\(FleetFormat.plural(ov.hosts.count, "server", "servers")) · houd een kaart ingedrukt voor acties")
            }

            Section("Geschiedenis") {
                if store.runs.isEmpty {
                    Text("Nog geen runs vastgelegd.").foregroundStyle(.secondary)
                }
                ForEach(store.runs.prefix(store.runsShown)) { r in
                    Button { store.sheet = .run(r.id) } label: { FleetRunRow(run: r) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("run-\(r.id)")
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if store.showMoreRunsButton {
                    Button {
                        Task { await store.showMoreRuns(api) }
                    } label: {
                        HStack {
                            Text("Meer laden")
                            Spacer()
                            if store.loadingMore { ProgressView() }
                        }
                    }
                    .disabled(store.loadingMore)
                }
            }
        }
        .listStyle(.insetGrouped)
        .animation(.smooth, value: store.runsShown)
    }

    private var heroTone: Color {
        if ov.running != nil { return .blue }
        if ov.problems.isEmpty { return .green }
        return ov.problems.contains { $0.type != "disk" } ? .red : .orange
    }

    /// Drie even grote knoppen (icoon boven titel, zoals op een contactkaart); de hoofdactie is blauw.
    @ViewBuilder private var actions: some View {
        Group {
            ActionButton("Nu bijwerken", systemImage: FleetFormat.updateSymbol, prominent: true) {
                confirm = FleetConfirm(action: .update, host: nil)
            }
            ActionButton("Schijfcontrole", systemImage: FleetFormat.diskSymbol) {
                confirm = FleetConfirm(action: .disk, host: nil)
            }
            ActionButton("Proefdraai", systemImage: FleetFormat.checkSymbol) {
                confirm = FleetConfirm(action: .check, host: nil)
            }
        }
        .disabled(store.isBusy)
    }

    private func problemRow(_ p: FleetProblem) -> some View {
        Button { store.sheet = .host(p.host) } label: {
            HStack(spacing: 12) {
                FleetIconTile(symbol: p.type == "disk" ? FleetFormat.diskSymbol : FleetFormat.failSymbol,
                              color: p.type == "disk" ? .orange : .red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(FleetFormat.hostName(p.host)).font(.body.weight(.medium))
                    Text(problemText(p)).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button {
                confirm = FleetConfirm(action: .update, host: p.host)
            } label: { Label("Bijwerken", systemImage: FleetFormat.updateSymbol) }
                .tint(.blue)
                .disabled(store.isBusy)
            Button {
                confirm = FleetConfirm(action: .disk, host: p.host)
            } label: { Label("Schijfcontrole", systemImage: FleetFormat.diskSymbol) }
                .tint(.indigo)
                .disabled(store.isBusy)
        }
    }

    private func problemText(_ p: FleetProblem) -> String {
        let first = p.msg.split(separator: "\n", omittingEmptySubsequences: true).first.map { String($0.prefix(140)) } ?? ""
        return first.isEmpty ? p.text : "\(p.text) — \(first)"
    }
}

// MARK: - Statuskaart bovenaan

private struct FleetHeroBackground: View {
    let tone: Color

    var body: some View {
        ZStack {
            Color(.secondarySystemGroupedBackground)
            RadialGradient(colors: [tone.opacity(0.22), .clear], center: .topLeading, startRadius: 0, endRadius: 320)
        }
    }
}

private struct FleetHero: View {
    let ov: FleetOverview

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let r = ov.running {
                running(r)
            } else {
                let s = state
                HStack(spacing: 16) {
                    icon(symbol: s.symbol, color: s.color)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.title).font(.title2.weight(.bold))
                        Text(s.sub).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            meta
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private var state: (symbol: String, color: Color, title: String, sub: String) {
        let total = ov.hosts.count
        if ov.lastAny == nil {
            return ("checkmark", .green, "Klaar om vast te leggen", "Zodra er een run is geweest, verschijnt hier alles.")
        }
        let n = ov.problems.count
        if n > 0 {
            let bad = ov.problems.contains { $0.type != "disk" }
            let okCount = total - Set(ov.problems.map(\.host)).count
            return ("exclamationmark", bad ? .red : .orange, FleetFormat.plural(n, "probleem", "problemen"),
                    "\(okCount) van \(total) servers zijn in orde")
        }
        var sub = "\(total) servers gezond"
        if let lu = ov.lastUpdate {
            sub += " · laatste update: \(FleetFormat.plural(lu.packages, "pakket", "pakketten")), "
                + "\(FleetFormat.plural(lu.containersUpdated, "container", "containers")) vernieuwd"
        }
        return ("checkmark", .green, "Alles in orde", sub)
    }

    private func icon(symbol: String, color: Color, spinning: Bool = false) -> some View {
        Image(systemName: symbol)
            .font(.title.weight(.bold))
            .foregroundStyle(.white)
            .symbolEffect(.rotate, options: .repeat(.continuous), isActive: spinning)
            .frame(width: 60, height: 60)
            .background(color.gradient, in: Circle())
            .shadow(color: color.opacity(0.45), radius: 10, y: 4)
    }

    @ViewBuilder
    private func running(_ r: FleetRun) -> some View {
        let total = max(r.inventoryTotal ?? 0, r.hostsTotal, 1)
        let done = r.hosts.filter { $0.status != "running" }.count
        let fraction = r.hostsTotal > 0 ? max(0.04, Double(done) / Double(total)) : 0.04
        HStack(spacing: 16) {
            icon(symbol: FleetFormat.busySymbol, color: .blue, spinning: true)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(r.label) bezig…").font(.title3.weight(.bold))
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text("Gestart \(FleetFormat.when(r.started)) \(FleetFormat.trigger(r.trigger)) · "
                         + FleetFormat.duration(r.started, ctx.date.timeIntervalSince1970))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: fraction)
                .tint(.blue)
                .animation(.smooth, value: fraction)
            HStack {
                Text(taskLine(r)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                Text("\(done)/\(total)").monospacedDigit()
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        Label("Live volgen", systemImage: "waveform")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.blue)
    }

    private func taskLine(_ r: FleetRun) -> String {
        [r.currentPlay, r.currentTask].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder
    private var meta: some View {
        let next = ov.schedule.first { $0.kind == "update" }
        let disk = ov.schedule.first { $0.kind == "disk" }
        Divider()
        VStack(spacing: 6) {
            metaRow("Laatste update", ov.lastUpdate.map { FleetFormat.when($0.started) } ?? "nog niet vastgelegd")
            if let next { metaRow("Volgende update", FleetFormat.when(next.at)) }
            if let disk { metaRow("Schijfcontrole", "dagelijks \(FleetFormat.clock(disk.at))") }
        }
        .font(.subheadline)
    }

    private func metaRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.semibold)
        }
    }
}

// MARK: - Geschiedenisregel

struct FleetRunRow: View {
    let run: FleetRun

    var body: some View {
        HStack(spacing: 12) {
            FleetIconTile(symbol: run.icon.symbol, color: run.icon.color, spinning: run.isRunning)
            VStack(alignment: .leading, spacing: 2) {
                Text(run.label).font(.body.weight(.medium)).lineLimit(1)
                Group {
                    Text("\(FleetFormat.when(run.started)) · \(FleetFormat.trigger(run.trigger))")
                    // Zoveel mogelijk details op één regel, zonder afgekapte "…"
                    let bits = run.detailBits
                    if !bits.isEmpty {
                        ViewThatFits(in: .horizontal) {
                            ForEach((1...bits.count).reversed(), id: \.self) { n in
                                Text(bits.prefix(n).joined(separator: " · "))
                            }
                        }
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            StatusBadge(run.pill.text, kind: run.pill.kind)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
