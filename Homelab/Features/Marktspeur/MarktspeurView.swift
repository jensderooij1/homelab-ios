import SwiftUI

enum MSRoute: Hashable {
    case search(Int)
    case run(id: Int, title: String)
}

/// Marktspeur-tab: eigen Marktplaats-zoekagent (Claude beoordeelt de advertenties).
struct MarktspeurView: View {
    @Environment(APIClient.self) private var api
    @Environment(AppRouter.self) private var router
    @State private var state: Loadable<[MSSearch]> = .idle
    @State private var settings: MSSettings?
    @State private var path: [MSRoute] = []
    @State private var showSettings = false
    @State private var showNew = false
    @State private var deleting: MSSearch?
    @State private var toast: MSToast?

    private var anyBusy: Bool { state.value?.contains(where: \.isBusy) ?? false }
    private var sheetOpen: Bool { showSettings || showNew }

    var body: some View {
        NavigationStack(path: $path) {
            LoadableView(state, retry: load) { searches in
                content(searches)
            }
            .navigationTitle("Marktspeur")
            .navigationDestination(for: MSRoute.self) { route in
                switch route {
                case .search(let id):
                    MSSearchDetailView(searchID: id, settings: settings)
                case .run(let id, let title):
                    MSRunDetailView(runID: id, title: title)
                }
            }
            // accountToolbar vóór de eigen toolbar: dan staat de avatar helemaal rechts.
            .accountToolbar()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Instellingen", systemImage: "gearshape") { showSettings = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Nieuwe zoekopdracht", systemImage: "plus") { showNew = true }
                }
            }
            .task { await load() }
            .task(id: anyBusy) {
                // Zoals de webversie: elke 4 s terwijl er gezocht wordt, anders elke minuut.
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(anyBusy ? 4 : 60))
                    if Task.isCancelled { break }
                    if !sheetOpen { await load() }
                }
            }
            .refreshable { await load() }
            .sheet(isPresented: $showSettings, onDismiss: { Task { await load() } }) {
                MSSettingsSheet { settings = $0 }
            }
            .sheet(isPresented: $showNew) {
                MSSearchSheet(search: nil, settings: settings) { saved in
                    toast = MSToast(text: "Eerste zoekronde gestart")
                    Task { await load() }
                    if let saved { path.append(.search(saved.id)) }
                }
            }
            .confirmationDialog(deleting.map { "“\($0.displayName)” en alle resultaten verwijderen?" } ?? "",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { s in
                Button("Verwijder", role: .destructive) { Task { await delete(s) } }
            }
            .msToast($toast)
            .onChange(of: router.pendingLink, initial: true) { _, link in
                guard case .search(let id)? = link else { return }
                router.pendingLink = nil
                showSettings = false
                showNew = false
                path = [.search(id)]
            }
        }
    }

    // MARK: Inhoud

    @ViewBuilder
    private func content(_ searches: [MSSearch]) -> some View {
        List {
            if let settings, !settings.loggedIn {
                Section {
                    MSCallout(title: "Nog één stap",
                              message: "Log in met je Claude-account, zodat Claude de advertenties kan beoordelen. Dit gaat via je eigen abonnement.") {
                        Button("Inloggen met Claude") { showSettings = true }
                            .buttonStyle(.glassProminent)
                            .padding(.top, 6)
                    }
                }
            }

            if searches.isEmpty {
                Section {
                    EmptyStateView("Nog geen zoekopdrachten", systemImage: "magnifyingglass",
                                   message: "Beschrijf wat je zoekt en waar het aan moet voldoen. Marktspeur zoekt een paar keer per dag en zet de beste vondsten voor je op een rij.",
                                   actionTitle: "Nieuwe zoekopdracht") { showNew = true }
                        .listRowBackground(Color.clear)
                } header: {
                    Text(subtitle(searches))
                }
            } else {
                Section {
                    ForEach(searches) { s in
                        NavigationLink(value: MSRoute.search(s.id)) {
                            MSSearchRow(search: s)
                        }
                        .accessibilityIdentifier("search-\(s.id)")
                        .swipeActions(edge: .trailing) {
                            Button("Verwijder", systemImage: "trash") { deleting = s }
                                .tint(.red)
                            Button("Nu zoeken", systemImage: "play.fill") { Task { await runNow(s) } }
                                .tint(.blue)
                        }
                        .swipeActions(edge: .leading) {
                            Button(s.active ? "Pauzeer" : "Activeer",
                                   systemImage: s.active ? "pause.fill" : "play.circle.fill") {
                                Task { await setActive(s, !s.active) }
                            }
                            .tint(s.active ? .orange : .green)
                        }
                        .contextMenu {
                            Button("Nu zoeken", systemImage: "play.fill") { Task { await runNow(s) } }
                                .disabled(s.isBusy)
                            Button(s.active ? "Pauzeer" : "Activeer",
                                   systemImage: s.active ? "pause" : "play.circle") {
                                Task { await setActive(s, !s.active) }
                            }
                            if let url = s.top1?.listing.url {
                                Divider()
                                MSLinkMenu(url: url)
                            }
                            Divider()
                            Button("Verwijder", systemImage: "trash", role: .destructive) { deleting = s }
                        }
                    }
                } header: {
                    Text(subtitle(searches))
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func subtitle(_ searches: [MSSearch]) -> String {
        guard !searches.isEmpty else { return "Jouw persoonlijke speurder op Marktplaats" }
        var t = "\(searches.count) zoekopdracht\(searches.count == 1 ? "" : "en")"
        if let next = searches.compactMap(\.nextRun).min() { t += " · volgende ronde \(MSFormat.when(next))" }
        return t
    }

    // MARK: Acties

    private func load() async {
        state.beginLoading()
        do {
            let list = try await api.getJSON("/api/searches")
            if let s = try? await api.getJSON("/api/settings") { settings = MSSettings(s) }
            state = .loaded((list.array ?? []).compactMap { MSSearch($0) })
            WidgetBridge.marktspeur(list: list)
        } catch {
            state.fail(error)
        }
    }

    private func runNow(_ s: MSSearch) async {
        do {
            let _: JSONValue = try await api.send(.post, "/api/searches/\(s.id)/run")
            toast = MSToast(text: "Zoekronde gestart")
            await load()
        } catch { toast = .error(error) }
    }

    private func setActive(_ s: MSSearch, _ active: Bool) async {
        do {
            let _: JSONValue = try await api.send(.patch, "/api/searches/\(s.id)", body: JSONValue.object(["active": .bool(active)]))
            Haptics.selection()
            toast = MSToast(text: active ? "Geactiveerd" : "Gepauzeerd")
            await load()
        } catch { toast = .error(error) }
    }

    private func delete(_ s: MSSearch) async {
        do {
            try await api.perform(.delete, "/api/searches/\(s.id)")
            toast = MSToast(text: "Verwijderd")
            await load()
        } catch { toast = .error(error) }
    }
}

// MARK: - Rij in de lijst

struct MSSearchRow: View {
    let search: MSSearch

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            MSThumb(url: search.top1?.listing.image, width: 88)
                .opacity(search.active ? 1 : 0.55)

            VStack(alignment: .leading, spacing: 3) {
                Text(search.displayName)
                    .font(.headline)
                    .lineLimit(1)
                if let t = search.top1 {
                    // Prijs + naam van de huidige #1, zoals een winkelfeed
                    (Text(MSFormat.euro(t.listing.priceCents)).fontWeight(.semibold).monospacedDigit()
                     + Text("  \(t.name)").foregroundStyle(.secondary))
                        .font(.subheadline)
                        .lineLimit(1)
                } else {
                    Text(search.brief)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                statusLine
                    .padding(.top, 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var statusLine: some View {
        HStack(spacing: 8) {
            let st = search.status
            if search.isBusy {
                HStack(spacing: 4) {
                    ProgressView().controlSize(.mini)
                    Text(st.0)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.blue)
            } else {
                StatusBadge(st.0, kind: st.1)
            }
            Group {
                if search.topCount > 0 {
                    Text("Top \(search.topCount)")
                }
                if let next = search.nextRun {
                    Label(MSFormat.when(next), systemImage: "clock")
                        .labelStyle(.titleAndIcon)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }
}
