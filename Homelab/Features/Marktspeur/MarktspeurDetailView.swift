import SwiftUI

enum MSDetailTab: String, CaseIterable, Identifiable {
    case top, all, history, brief
    var id: String { rawValue }
    var title: String {
        switch self {
        case .top: "Top"
        case .all: "Alles"
        case .history: "Historie"
        case .brief: "Opdracht"
        }
    }
}

/// Eén zoekopdracht: rapport (Top), alle advertenties, historie en de opdracht/het zoekplan.
struct MSSearchDetailView: View {
    let searchID: Int
    let settings: MSSettings?

    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss
    @State private var state: Loadable<MSSearch> = .idle
    @State private var tab: MSDetailTab = .top
    @State private var listings: Loadable<[MSListing]> = .idle
    @State private var runs: Loadable<[MSRun]> = .idle
    @State private var query = ""
    @State private var showEdit = false
    @State private var showPlan = false
    @State private var confirmReplan = false
    @State private var confirmDelete = false
    @State private var working = false
    @State private var toast: MSToast?

    private var busy: Bool { state.value?.isBusy ?? false }

    var body: some View {
        LoadableView(state, retry: load) { s in
            content(s)
        }
        .navigationTitle(state.value?.displayName ?? "Zoekopdracht")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if let s = state.value {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Bewerken", systemImage: "pencil") { showEdit = true }
                        if s.plan != nil {
                            Button("Zoekplan aanpassen", systemImage: "slider.horizontal.3") { showPlan = true }
                        }
                        Button(s.active ? "Pauzeer" : "Activeer", systemImage: s.active ? "pause" : "play.circle") {
                            Task { await setActive(!s.active) }
                        }
                        if !s.emailTo.isEmpty && s.reportRunID != nil {
                            Button("Mail rapport nu", systemImage: "envelope") { Task { await mailNow(s) } }
                        }
                        Divider()
                        Button("Verwijder", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: {
                        Label("Meer", systemImage: "ellipsis")
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Zoek in advertenties")
        .onChange(of: query) { _, q in if !q.isEmpty && tab != .all { tab = .all } }
        .task { await load() }
        .task(id: busy) {
            // Tijdens een zoekronde elke 2 s de voortgang ophalen (zoals de webversie).
            guard busy else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                if Task.isCancelled { break }
                if !showEdit && !showPlan { await load() }
            }
        }
        .task(id: tab) { await loadTab(force: false) }
        .refreshable {
            await load()
            await loadTab(force: true)
        }
        .sheet(isPresented: $showEdit) {
            if let s = state.value {
                MSSearchSheet(search: s, settings: settings, onSaved: { _ in
                    toast = MSToast(text: "Bewaard")
                    Task { await load() }
                }, onDeleted: { dismiss() })
            }
        }
        .sheet(isPresented: $showPlan) {
            if let s = state.value, let plan = s.plan {
                MSPlanSheet(searchID: s.id, plan: plan) {
                    toast = MSToast(text: "Zoekplan bewaard")
                    Task { await load() }
                }
            }
        }
        .confirmationDialog("Het zoekplan wordt bij de volgende ronde opnieuw door Claude gemaakt. Doorgaan?",
                            isPresented: $confirmReplan, titleVisibility: .visible) {
            Button("Opnieuw laten bedenken") { Task { await replan() } }
        }
        .confirmationDialog("“\(state.value?.displayName ?? "")” en alle resultaten verwijderen?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Verwijder", role: .destructive) { Task { await delete() } }
        }
        .msToast($toast)
    }

    // MARK: Inhoud

    @ViewBuilder
    private func content(_ s: MSSearch) -> some View {
        List {
            // Acties (in de header: in een kaartloze lijstrij tekent iOS 26 een grijze band achter glazen
            // knoppen, zie ActionButtonRow) + weergavekiezer; randen lijnen uit met de lijstkaarten.
            Section {
                Picker("Weergave", selection: $tab) {
                    ForEach(MSDetailTab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .onChange(of: tab) { Haptics.selection() }
                .metricGridRow()
                .listRowSeparator(.hidden)
            } header: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(subtitle(s))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, 16)
                    actions(s)
                        .padding(.bottom, 12)
                }
                .actionRowHeader()
            }

            statusSections(s)

            switch tab {
            case .top: MSReportSections(report: s.report, busy: busy)
            case .all: allSections
            case .history: historySections(s)
            case .brief: briefSections(s)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .animation(.default, value: tab)
    }

    /// Twee hoofdacties; "Mail rapport nu", pauzeren en verwijderen staan in het ⋯-menu.
    private func actions(_ s: MSSearch) -> some View {
        ActionButtonRow {
            if busy {
                ActionButton("Bezig…", systemImage: "hourglass", prominent: true) {}
                    .disabled(true)
            } else {
                ActionButton("Nu zoeken", systemImage: "play.fill", prominent: true) {
                    Task { await runNow() }
                }
                .disabled(working)
            }
            ActionButton("Bewerken", systemImage: "pencil") { showEdit = true }
        }
    }

    private func subtitle(_ s: MSSearch) -> String {
        var parts: [String] = []
        if let n = s.lastRun?.nFound, n > 0 { parts.append("\(n) advertenties") }
        if let d = s.reportAt { parts.append("geanalyseerd \(Self.shortDate(d))") }
        if s.active {
            if let next = s.nextRun { parts.append("volgende \(MSFormat.when(next))") }
        } else {
            parts.append("gepauzeerd")
        }
        let t = parts.joined(separator: " · ")
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// "vandaag 14:05" / "5 min geleden" voor vandaag, anders "6 dec" (past op één regel).
    private static func shortDate(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return MSFormat.when(d) }
        return d.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "nl_NL")))
    }

    @ViewBuilder
    private func statusSections(_ s: MSSearch) -> some View {
        if let lr = s.lastRun, lr.isBusy {
            Section {
                MSActivityView(run: lr)
            }
        } else if let lr = s.lastRun, lr.status == "error" {
            Section {
                MSCallout(title: "Laatste run mislukt\(lr.finishedAt.map { " · " + MSFormat.when($0) } ?? "")",
                          message: lr.error ?? "Onbekende fout", kind: .fail)
            }
        } else if let lr = s.lastRun, lr.status == "unchanged" {
            Section {
                Label("Laatste controle \(lr.finishedAt.map { MSFormat.when($0) } ?? ""): geen nieuwe advertenties, top ongewijzigd.",
                      systemImage: "checkmark.seal")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        if let err = s.mailError, !busy {
            Section {
                MSCallout(title: "Rapport mailen mislukt\(s.mailErrorAt.map { " · " + MSFormat.when($0) } ?? "")",
                          message: err, kind: .fail) {
                    Text("Controleer Instellingen → E-mail en probeer het opnieuw met Mail nu.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Alles

    @ViewBuilder
    private var allSections: some View {
        if let items = listings.value {
            let words = query.lowercased().split(separator: " ").map(String.init)
            let filtered = words.isEmpty ? items : items.filter { x in
                let key = "\(x.snap.title) \(x.snap.city) \(x.snap.sellerName ?? "")".lowercased()
                return words.allSatisfy { key.contains($0) }
            }
            let active = filtered.filter(\.active)
            let earlier = filtered.filter { !$0.active }
            if let e = listings.error {
                Section { ErrorBanner(e) { await loadTab(force: true) } }
            }
            if items.isEmpty {
                Section { ContentUnavailableView("Nog niets gevonden", systemImage: "tray") }
            } else if filtered.isEmpty {
                Section { ContentUnavailableView.search(text: query) }
            } else {
                if !active.isEmpty {
                    Section("Nu online · \(active.count)") {
                        ForEach(active) { MSListingRow(listing: $0) }
                    }
                }
                if !earlier.isEmpty {
                    Section("Eerder gezien · \(earlier.count)") {
                        ForEach(earlier.prefix(150)) { MSListingRow(listing: $0) }
                    }
                }
            }
        } else if let e = listings.error {
            Section { ErrorBanner(e) { await loadTab(force: true) } }
        } else {
            Section { ProgressView().frame(maxWidth: .infinity).padding() }
        }
    }

    // MARK: Historie

    @ViewBuilder
    private func historySections(_ s: MSSearch) -> some View {
        if let list = runs.value {
            Section {
                ForEach(list) { r in
                    NavigationLink(value: MSRoute.run(id: r.id, title: s.displayName)) {
                        MSRunRow(run: r)
                    }
                    .accessibilityIdentifier("msrun-\(r.id)")
                }
            } header: {
                Text("\(list.count) rondes")
            }
            if let e = runs.error {
                Section { ErrorBanner(e) { await loadTab(force: true) } }
            }
        } else if let e = runs.error {
            Section { ErrorBanner(e) { await loadTab(force: true) } }
        } else {
            Section { ProgressView().frame(maxWidth: .infinity).padding() }
        }
    }

    // MARK: Opdracht

    @ViewBuilder
    private func briefSections(_ s: MSSearch) -> some View {
        Section("Zoekopdracht") {
            MSBriefText(brief: s.brief)
        }
        Section {
            if let p = s.plan {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Zoektermen").font(.footnote).foregroundStyle(.secondary)
                    MSFlowLayout(spacing: 6) {
                        ForEach(p.queries, id: \.self) { MSChip(text: $0, tint: .blue) }
                    }
                }
                .padding(.vertical, 4)
                LabeledContent("Maximumprijs (filter)", value: p.maxPrice.map { MSFormat.euro(amount: $0) } ?? "geen")
                LabeledContent("Minimumprijs (filter)", value: p.minPrice.map { MSFormat.euro(amount: $0) } ?? "geen")
                LabeledContent("Afstand", value: "\(p.distanceKm.map { "\($0) km" } ?? "heel Nederland") vanaf \(p.zipCode ?? (s.zipCode.isEmpty ? (settings?.zipCode ?? "–") : s.zipCode))")
                LabeledContent("Top", value: "\(p.topN)")
                LabeledContent("Zakelijke verkopers", value: p.includeBusiness ? "ja" : "nee")
                VStack(alignment: .leading, spacing: 8) {
                    Text("Titels met deze woorden worden overgeslagen").font(.footnote).foregroundStyle(.secondary)
                    if p.excludeTerms.isEmpty {
                        Text("geen").foregroundStyle(.secondary)
                    } else {
                        MSFlowLayout(spacing: 6) {
                            ForEach(p.excludeTerms, id: \.self) { MSChip(text: $0) }
                        }
                    }
                }
                .padding(.vertical, 4)
            } else {
                Text("Wordt gemaakt bij de eerste zoekronde.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Zoekplan")
        } footer: {
            if s.plan != nil {
                Text("Het zoekplan maakt Claude uit je opdracht. Marktplaats doorzoeken gebeurt daarna zonder Claude.")
            }
        }
        if s.plan != nil {
            Section {
                Button("Zoekplan aanpassen", systemImage: "slider.horizontal.3") { showPlan = true }
                Button("Opnieuw laten bedenken", systemImage: "arrow.triangle.2.circlepath") { confirmReplan = true }
                    .disabled(working)
            }
        }
        Section("Planning") {
            LabeledContent("Zoektijden", value: s.schedule.isEmpty ? "geen" : s.schedule.joined(separator: ", "))
            LabeledContent("Status", value: s.active ? "actief" : "gepauzeerd")
            if !s.zipCode.isEmpty { LabeledContent("Postcode", value: s.zipCode) }
        }
        Section("Rapport mailen") {
            LabeledContent("Mailen", value: MSSearchSheet.mailModeTitle(s.emailMode))
            if !s.emailTo.isEmpty { LabeledContent("Naar", value: s.emailTo) }
        }
    }

    // MARK: Laden & acties

    private func load() async {
        let wasBusy = busy
        state.beginLoading()
        do {
            let v = try await api.getJSON("/api/searches/\(searchID)")
            guard let s = MSSearch(v) else { throw APIError.decoding("Onverwacht antwoord") }
            state = .loaded(s)
            WidgetBridge.marktspeurDetail(v)
            if wasBusy && !s.isBusy {
                // ronde klaar: tabbladen met lijsten opnieuw ophalen
                Haptics.success()
                await loadTab(force: true)
            }
        } catch {
            state.fail(error)
        }
    }

    private func loadTab(force: Bool) async {
        switch tab {
        case .all:
            if listings.value != nil && !force { return }
            listings.beginLoading()
            do {
                let v = try await api.getJSON("/api/searches/\(searchID)/listings")
                listings = .loaded((v.array ?? []).map { MSListing($0) })
            } catch { listings.fail(error) }
        case .history:
            if runs.value != nil && !force { return }
            runs.beginLoading()
            do {
                let v = try await api.getJSON("/api/searches/\(searchID)/runs")
                runs = .loaded((v.array ?? []).compactMap { MSRun($0) })
            } catch { runs.fail(error) }
        default:
            if force {
                listings = .idle
                runs = .idle
            }
        }
    }

    private func runNow() async {
        working = true
        defer { working = false }
        do {
            let _: JSONValue = try await api.send(.post, "/api/searches/\(searchID)/run")
            toast = MSToast(text: "Zoekronde gestart")
            await load()
        } catch { toast = .error(error) }
    }

    private func mailNow(_ s: MSSearch) async {
        working = true
        defer { working = false }
        do {
            let r: JSONValue = try await api.send(.post, "/api/searches/\(searchID)/mail", body: JSONValue.object([:]))
            let to = r["to"]?.msStrings.joined(separator: ", ") ?? s.emailTo
            toast = MSToast(text: "Gemaild naar \(to)")
            if s.mailError != nil { await load() }
        } catch { toast = .error(error) }
    }

    private func setActive(_ active: Bool) async {
        do {
            let _: JSONValue = try await api.send(.patch, "/api/searches/\(searchID)", body: JSONValue.object(["active": .bool(active)]))
            toast = MSToast(text: active ? "Geactiveerd" : "Gepauzeerd")
            await load()
        } catch { toast = .error(error) }
    }

    private func replan() async {
        working = true
        defer { working = false }
        do {
            let _: JSONValue = try await api.send(.patch, "/api/searches/\(searchID)", body: JSONValue.object(["replan": .bool(true)]))
            let _: JSONValue = try await api.send(.post, "/api/searches/\(searchID)/run")
            toast = MSToast(text: "Nieuw zoekplan wordt gemaakt")
            await load()
        } catch { toast = .error(error) }
    }

    private func delete() async {
        do {
            try await api.perform(.delete, "/api/searches/\(searchID)")
            Haptics.success()
            dismiss()
        } catch { toast = .error(error) }
    }
}

// MARK: - Opdrachttekst

/// De opdracht zoals de gebruiker hem schreef; markdown-kopjes ("## Harde eisen") worden vet in plaats van "##".
struct MSBriefText: View {
    let brief: String

    var body: some View {
        let lines = brief.components(separatedBy: "\n")
        lines.enumerated().reduce(Text("")) { acc, el in
            let (i, line) = el
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let piece: Text = trimmed.hasPrefix("#")
                ? Text(trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)).fontWeight(.semibold)
                : Text(line)
            return acc + (i == 0 ? piece : Text("\n") + piece)
        }
        .font(.body)
        .textSelection(.enabled)
    }
}

// MARK: - Voortgang van een lopende ronde

struct MSActivityView: View {
    let run: MSRun

    var body: some View {
        let log = Array(run.log.reversed())
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProgressView()
                Text(run.status == "queued" ? "In de wachtrij…" : (log.first?.message ?? "Bezig…"))
                    .font(.subheadline.weight(.semibold))
                    .contentTransition(.opacity)
                    .animation(.default, value: log.first?.message)
            }
            if !log.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(log.prefix(40).enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(line.date.map(MSFormat.hhmm) ?? "")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .frame(width: 40, alignment: .leading)
                            Text(line.message).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Historie-rij

struct MSRunRow: View {
    let run: MSRun

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(run.startedAt.map { MSFormat.when($0) } ?? "–")
                    Text("· \(run.isManual ? "handmatig" : "gepland")").foregroundStyle(.secondary).font(.subheadline)
                }
                let sub = run.subtitle
                if !sub.isEmpty {
                    Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            let st = run.statusLabel
            StatusBadge(st.0, kind: st.1)
        }
    }
}

// MARK: - Run-detail

/// Eén zoekronde: overzicht, (ouder) rapport, logboek en verbruik.
struct MSRunDetailView: View {
    let runID: Int
    let title: String

    @Environment(APIClient.self) private var api
    @State private var state: Loadable<MSRun> = .idle
    @State private var showLog = false

    var body: some View {
        LoadableView(state, retry: load) { run in
            List {
                Section {
                    let st = run.statusLabel
                    LabeledContent("Status") { StatusBadge(st.0, kind: st.1) }
                    LabeledContent("Gestart", value: run.startedAt.map { $0.fullDutch() } ?? "–")
                    if let d = run.duration { LabeledContent("Duur", value: MSFormat.duration(d)) }
                    LabeledContent("Aanleiding", value: run.isManual ? "handmatig" : "gepland")
                    if run.nFound > 0 {
                        LabeledContent("Gevonden", value: "\(run.nFound)")
                        LabeledContent("Nieuw", value: "\(run.nNew)")
                    }
                } header: {
                    Text(title)
                }
                if run.isBusy {
                    Section { MSActivityView(run: run) }
                }
                if let err = run.error {
                    Section { MSCallout(title: "Mislukt", message: err, kind: .fail) }
                }
                if run.status == "ok" {
                    if let f = run.finishedAt {
                        Section {
                            MSCallout(title: "Ouder rapport", message: "Je bekijkt het rapport van \(MSFormat.when(f)).", kind: .info)
                        }
                    }
                    MSReportSections(report: run.report)
                }
                if !run.log.isEmpty {
                    Section {
                        DisclosureGroup("Logboek (\(run.log.count))", isExpanded: $showLog) {
                            ForEach(Array(run.log.enumerated()), id: \.offset) { _, line in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(line.date.map(MSFormat.hhmm) ?? "")
                                        .font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                                        .frame(width: 40, alignment: .leading)
                                    Text(line.message).font(.caption)
                                }
                            }
                        }
                    }
                }
                if let usage = run.usage?.object, !usage.isEmpty {
                    Section("Verbruik") {
                        ForEach(usage.keys.sorted(), id: \.self) { phase in
                            MSUsageRow(phase: phase, value: usage[phase] ?? .null)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
        .navigationTitle("Zoekronde")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .task(id: state.value?.isBusy ?? false) {
            guard state.value?.isBusy == true else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                if Task.isCancelled { break }
                await load()
            }
        }
        .refreshable { await load() }
    }

    private func load() async {
        state.beginLoading()
        do {
            let v = try await api.getJSON("/api/runs/\(runID)")
            guard let r = MSRun(v) else { throw APIError.decoding("Onverwacht antwoord") }
            state = .loaded(r)
        } catch { state.fail(error) }
    }
}

private struct MSUsageRow: View {
    let phase: String
    let value: JSONValue

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(phase == "plan" ? "Zoekplan" : phase == "analyse" ? "Analyse" : phase.capitalized)
                .font(.subheadline.weight(.semibold))
            let models = value["models"]?.msStrings ?? []
            if !models.isEmpty {
                Text(models.map { MSSettings.modelLabels[$0] ?? $0 }.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            let raw: [String?] = [
                tokens("in", value["input_tokens"]),
                tokens("uit", value["output_tokens"]),
                tokens("cache gelezen", value["cache_read_tokens"]),
                tokens("cache geschreven", value["cache_write_tokens"]),
                webSearches,
                value["turns"]?.int.map { "\($0) beurten" },
                value["duration_ms"]?.double.map { MSFormat.duration($0 / 1000) },
            ]
            let parts = raw.compactMap { $0 }
            if !parts.isEmpty {
                Text(parts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var webSearches: String? {
        guard let n = value["web_searches"]?.int, n > 0 else { return nil }
        return "\(n) webzoekacties"
    }

    private func tokens(_ label: String, _ v: JSONValue?) -> String? {
        guard let n = v?.int, n > 0 else { return nil }
        return "\(n.formatted(.number.locale(Locale(identifier: "nl_NL")))) \(label)"
    }
}

extension MSRun {
    var subtitle: String {
        var parts: [String] = []
        if nFound > 0 { parts.append("\(nFound) gevonden · \(nNew) nieuw") }
        if let error { parts.append(error) }
        if let d = duration { parts.append(MSFormat.duration(d)) }
        return parts.joined(separator: " · ")
    }
}
