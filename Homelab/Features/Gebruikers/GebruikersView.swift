import SwiftUI

/// Gebruikers-tab: SSO-accounts bekijken, toevoegen, uitnodigen, wachtwoord-reset, uitzetten en verwijderen.
struct GebruikersView: View {
    @Environment(APIClient.self) private var api
    @Environment(\.openURL) private var openURL
    @State private var store = GBStore()
    @State private var search = ""
    @State private var showAdd = false
    @State private var showMail = false
    @State private var confirmDelete: GBUser?
    @State private var busy: Set<Int> = []

    var body: some View {
        @Bindable var store = store
        NavigationStack(path: $store.path) {
            LoadableView(store.list, retry: { await store.load(api) }) { data in
                list(data)
            }
            .navigationTitle("Gebruikers")
            .navigationDestination(for: Int.self) { pk in
                GBUserDetailView(pk: pk)
            }
            .searchable(text: $search, prompt: "Zoek op naam of e-mail")
            // Avatar vóór de eigen toolbar, zodat hij helemaal rechts komt (zie DesignSystem/README).
            .accountToolbar()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Persoon toevoegen", systemImage: "person.badge.plus") { showAdd = true }
                        .disabled(store.list.value == nil)
                }
            }
            .task { await store.load(api) }
            .task { await AppCatalogStore.shared.load(api: api) }
            .refreshable { await store.load(api) }
        }
        .environment(store)
        .modifier(GBToastModifier(store: store))
        .sheet(isPresented: $showAdd) {
            GBAddUserSheet().environment(store)
        }
        .sheet(isPresented: $showMail) {
            GBMailSheet().environment(store)
        }
        .sheet(item: $store.linkResult) { r in
            GBLinkResultSheet(presentation: r).environment(store)
        }
        .confirmationDialog(confirmDelete.map { "\($0.name) verwijderen?" } ?? "",
                            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            titleVisibility: .visible, presenting: confirmDelete) { u in
            Button("Verwijderen", role: .destructive) {
                Task { busy.insert(u.pk); _ = await store.delete(u.pk, api: api); busy.remove(u.pk) }
            }
            Button("Annuleren", role: .cancel) {}
        } message: { u in
            Text(GBUserDetailView.deleteMessage(u.name))
        }
    }

    @ViewBuilder private func list(_ data: GBUsersResponse) -> some View {
        let people = data.users.filter { !$0.isSuperuser }
        let notIn = people.filter { $0.status == "invited" || $0.status == "never" }.count
        let shown = data.users.filter { $0.matches(search) }
        List {
            if data.mail.status.tone == .bad && search.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Uitnodigingsmails komen nu niet aan.").font(.subheadline.weight(.semibold))
                                Text("De mailserver accepteert het mailwachtwoord niet meer (app-specifieke wachtwoorden verlopen soms). Tot je het vernieuwt kun je de link zelf doorsturen.")
                                    .font(.footnote)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                        Button("Mailwachtwoord instellen") { showMail = true }
                            .buttonStyle(.glass)
                            .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color.orange.opacity(0.14))
            }

            if search.isEmpty {
                let active = people.filter { $0.status == "active" }.count
                Section {
                    MetricGrid([
                        MetricTile("\(people.count)", label: people.count == 1 ? "persoon" : "personen"),
                        MetricTile("\(active)", label: "actief", tint: .green),
                        MetricTile("\(notIn)", label: "nooit ingelogd", tint: notIn > 0 ? .orange : nil),
                    ], columns: 3)
                }
                .metricGridRow()
            }

            Section {
                if shown.isEmpty {
                    Text(search.isEmpty ? "Nog niemand." : "Niemand gevonden.")
                        .foregroundStyle(.secondary)
                }
                ForEach(shown) { u in
                    NavigationLink(value: u.pk) {
                        row(u, options: data.access)
                    }
                    .accessibilityIdentifier("user-\(u.pk)")
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if u.manageable {
                            Button("Verwijderen", systemImage: "trash", role: .destructive) { confirmDelete = u }
                                .tint(.red)
                            Button(u.isActive ? "Uitzetten" : "Aanzetten",
                                   systemImage: u.isActive ? "person.slash" : "person.crop.circle.badge.checkmark") {
                                toggleActive(u)
                            }
                            .tint(u.isActive ? .orange : .green)
                        }
                    }
                    .swipeActions(edge: .leading) {
                        if u.manageable && u.isActive {
                            Button(u.linkKind == "invite" ? "Uitnodigen" : "Reset", systemImage: "envelope") {
                                send(u, mail: true)
                            }
                            .tint(.blue)
                        }
                    }
                    .contextMenu { menu(u) }
                }
            } header: {
                Text("Mensen")
            } footer: {
                if search.isEmpty && !shown.isEmpty {
                    Text("Accounts in \(AppConfig.ssoName). Veeg over een rij of houd hem ingedrukt voor snelle acties.")
                }
            }

            if search.isEmpty {
                Section("Mail") {
                    let s = data.mail.status
                    Button { showMail = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "envelope.fill")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(Color.blue.gradient, in: RoundedRectangle(cornerRadius: DS.iconTileRadius, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mail voor uitnodigingen")
                                    .foregroundStyle(Color.primary)
                                Text(s.sub)
                                    .font(.footnote)
                                    .foregroundStyle(Color.secondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 8)
                            StatusBadge(s.label, kind: s.tone == .ok ? .ok : s.tone == .bad ? .fail : .warn)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color(.tertiaryLabel))
                        }
                        .contentShape(Rectangle())
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("gb-mail-row")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func row(_ u: GBUser, options: [GBAccessOption]) -> some View {
        HStack(spacing: 12) {
            GBAvatar(name: u.name, username: u.username, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(u.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if busy.contains(u.pk) {
                        ProgressView().controlSize(.small)
                    } else {
                        let b = u.statusBadge
                        StatusBadge(b.text, kind: b.kind)
                            .fixedSize()
                    }
                }
                Text(subtitle(u, options: options))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }

    /// Apps + laatste login; "nooit ingelogd" staat al in het label, dan niet nog eens.
    private func subtitle(_ u: GBUser, options: [GBAccessOption]) -> String {
        let apps = u.accessSummary(options)
        guard u.lastLogin != nil || u.status == "invited" else { return apps }
        let login = u.loginSummary
        return login == "nooit ingelogd" ? apps : "\(apps) · \(login)"
    }

    @ViewBuilder private func menu(_ u: GBUser) -> some View {
        if u.manageable {
            if u.isActive {
                Button(u.linkKind == "invite" ? "Uitnodiging mailen" : "Wachtwoord-reset mailen", systemImage: "envelope") {
                    send(u, mail: true)
                }
                Button("Alleen link", systemImage: "link") { send(u, mail: false) }
            }
            Button(u.isActive ? "Account uitzetten" : "Account weer aanzetten",
                   systemImage: u.isActive ? "person.slash" : "person.crop.circle.badge.checkmark") {
                toggleActive(u)
            }
            Button("Verwijderen", systemImage: "trash", role: .destructive) { confirmDelete = u }
        } else {
            Button("Open in \(AppConfig.ssoName)", systemImage: "arrow.up.forward.app") {
                if let url = GBFormat.adminURL(pk: u.pk) {
                    openURL(url)
                }
            }
        }
    }

    private func send(_ u: GBUser, mail: Bool) {
        Task {
            busy.insert(u.pk)
            if mail { store.show("Versturen…") }
            await store.sendLink(u.pk, kind: u.linkKind, mail: mail, api: api)
            busy.remove(u.pk)
        }
    }

    private func toggleActive(_ u: GBUser) {
        Task {
            busy.insert(u.pk)
            await store.patch(u.pk, GBPatchBody(isActive: !u.isActive),
                              ok: u.isActive ? "Account staat uit: inloggen kan niet meer" : "Account staat weer aan", api: api)
            busy.remove(u.pk)
        }
    }
}
