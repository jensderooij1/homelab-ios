import SwiftUI

/// Eén persoon: status, wachtwoord/passkey/login, apps, toegang aanpassen, gegevens, activiteit, uitzetten/verwijderen.
struct GBUserDetailView: View {
    let pk: Int
    @Environment(APIClient.self) private var api
    @Environment(GBStore.self) private var store
    @Environment(\.openURL) private var openURL

    @State private var loadError: Error?
    @State private var sending: Bool? = nil        // mail = true, alleen link = false
    @State private var patching = false
    @State private var pendingAccess: Set<String>?
    @State private var editName = ""
    @State private var editEmail = ""
    @State private var formLoadedFor: String?
    /// Bewerkte waarden van extra velden (`GBAccessOption.needs`), per veldnaam.
    @State private var extraEdits: [String: String] = [:]
    /// Optie waarvoor eerst een extra veld moet worden ingevuld (alert).
    @State private var askExtra: GBAccessOption?
    @State private var extraPrompt = ""
    @State private var confirmDelete = false
    @State private var deleting = false

    static func deleteMessage(_ name: String) -> String {
        "Het \(AppConfig.ssoName)-account van \(name) wordt verwijderd. Inloggen op je diensten werkt dan niet meer.\n\n"
            + "• Kan niet worden teruggedraaid\n"
            + "• Accounts in de apps zelf (bijv. met kijkgeschiedenis) blijven daar bestaan\n"
            + "• Alleen tijdelijk blokkeren? Kies dan “Account uitzetten”"
    }

    var body: some View {
        Group {
            if let u = store.user(pk) {
                content(u)
            } else if let loadError {
                EmptyStateView("Laden mislukt", systemImage: "wifi.exclamationmark", message: loadError.localizedDescription,
                               actionTitle: "Opnieuw proberen") { Task { await load() } }
            } else {
                LoadingView()
            }
        }
        .navigationTitle(store.user(pk)?.name ?? "Gebruiker")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .alert(askExtra.map { "\($0.label)-gebruiker" } ?? "Gebruiker",
               isPresented: Binding(get: { askExtra != nil }, set: { if !$0 { askExtra = nil } }),
               presenting: askExtra) { opt in
            TextField("Gebruikersnaam", text: $extraPrompt)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Annuleren", role: .cancel) {}
            Button("Opslaan") { setExtra(opt, extraPrompt, turnOn: true) }
        } message: { opt in
            Text("Moet al bestaan in \(opt.label); daar wordt diegene mee ingelogd.")
        }
        .confirmationDialog("\(store.user(pk)?.name ?? "Account") verwijderen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Verwijderen", role: .destructive) { Task { await delete() } }
            Button("Annuleren", role: .cancel) {}
        } message: {
            Text(Self.deleteMessage(store.user(pk)?.name ?? ""))
        }
    }

    private func load() async {
        do {
            try await store.loadDetail(pk, api)
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error
            if store.user(pk) != nil { store.show("Laden mislukt: \(error.localizedDescription)") }
        }
    }

    // MARK: inhoud

    @ViewBuilder private func content(_ u: GBUser) -> some View {
        List {
            header(u)
            if !u.manageable { adminNote(u) }
            if u.manageable && u.isActive { actions(u) }
            tiles(u)
            appsSection(u)
            if u.manageable {
                GBAccessSections(options: store.accessOptions, selected: pendingAccess ?? Set(u.access),
                                 disabled: patching, onToggle: { opt, on in toggle(u, opt, on) },
                                 extra: { opt in opt.needsExtraField ? AnyView(extraRow(u, opt)) : nil },
                                 header: "Toegang aanpassen",
                                 footer: accessFooter(u))
                detailsForm(u)
            }
            activitySection(u)
            if u.manageable { dangerSection(u) }
        }
        .listStyle(.insetGrouped)
        .onAppear { syncForm(u) }
        .onChange(of: formKey(u)) { _, _ in syncForm(u) }
    }

    private var extraFields: [String] {
        store.accessOptions.compactMap(\.needs).filter { !$0.isEmpty }
    }

    private func formKey(_ u: GBUser) -> String {
        ([u.name, u.email] + extraFields.map { u.extraValue($0) ?? "" }).joined(separator: "|")
    }

    private func syncForm(_ u: GBUser) {
        let key = formKey(u)
        guard formLoadedFor != key else { return }
        formLoadedFor = key
        editName = u.name
        editEmail = u.email
        for f in extraFields { extraEdits[f] = u.extraValue(f) ?? "" }
    }

    private func accessFooter(_ u: GBUser) -> String {
        let base = "Wijzigingen gelden meteen; \(AppConfig.ssoName) kan een eerdere weigering nog tot 5 minuten onthouden."
        guard let p = u.pendingOption(store.accessOptions) else { return base }
        return base + " \(p.label) maakt het account aan zodra diegene voor het eerst inlogt via “Inloggen met \(AppConfig.ssoName)”."
    }

    private func header(_ u: GBUser) -> some View {
        Section {
            VStack(spacing: 8) {
                GBAvatar(name: u.name, username: u.username, avatarURL: u.avatarURL, size: 72)
                Text(u.name).font(.title2.weight(.bold)).multilineTextAlignment(.center)
                Group {
                    if u.email.isEmpty {
                        Text("Logt in met \(Text(u.username).bold().foregroundStyle(.primary))")
                    } else {
                        Text("Logt in met \(Text(u.username).bold().foregroundStyle(.primary)) of \(Text(u.email).bold().foregroundStyle(.primary))")
                    }
                }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                let b = u.statusBadge
                StatusBadge(b.text, kind: b.kind)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
    }

    private func adminNote(_ u: GBUser) -> some View {
        Section {
            Text(u.isSuperuser
                 ? "Dit is jouw beheerdersaccount. Dat beheer je in \(AppConfig.ssoName) zelf; Homelab mag er bewust niet aan komen."
                 : "Dit account beheer je in \(AppConfig.ssoName) zelf; Homelab mag er bewust niet aan komen.")
                .font(.subheadline)
            if let url = GBFormat.adminURL(pk: u.pk) {
                Link(destination: url) {
                    Label("Open in \(AppConfig.ssoName)", systemImage: "arrow.up.forward.app")
                }
            }
        }
    }

    @ViewBuilder private func actions(_ u: GBUser) -> some View {
        let kind = u.linkKind
        ActionButtonSection {
            ActionButton(sending == true ? "Versturen…" : (kind == "invite" ? "Uitnodigen" : "Reset mailen"),
                         systemImage: "envelope.fill", prominent: true) {
                send(u, kind: kind, mail: true)
            }
            .disabled(sending != nil)
            ActionButton(sending == false ? "Link maken…" : "Alleen link", systemImage: "link") {
                send(u, kind: kind, mail: false)
            }
            .disabled(sending != nil)
        } footer: {
            if let inv = u.invite {
                Text(inviteNote(inv))
            } else if sending == true {
                Text("\(AppConfig.ssoName) verstuurt de mail; Homelab wacht tot ~15 s op bevestiging.")
            } else {
                Text(kind == "invite"
                     ? "Met de uitnodiging stelt diegene zelf een wachtwoord in."
                     : "Met de reset-link kiest diegene een nieuw wachtwoord.")
            }
        }
    }

    private func inviteNote(_ inv: GBInvite) -> String {
        var s = (inv.kind == "invite" ? "Uitnodiging" : "Reset-link") + " gemaakt \(inv.at?.relativeDutch() ?? "")"
        if inv.mail == "sent" { s += " en gemaild" } else if inv.mail == "unconfirmed" { s += ", mail niet bevestigd" }
        s += " · " + (inv.valid ? "geldig tot \(inv.expires?.gbDay ?? "—")" : "verlopen")
        return s
    }

    private func tiles(_ u: GBUser) -> some View {
        let pw = u.password
        let pwValue = pw.set ? (pw.by == "admin" ? "Tijdelijk" : "Ingesteld") : "Nog niet"
        let pwLabel: String = {
            guard pw.set else { return "wachtwoord" }
            if pw.by == "admin" { return "wachtwoord" }
            return pw.at.map { "op \($0.shortDutch())" } ?? "wachtwoord"
        }()
        let pwTint: Color = pw.set && pw.by != "admin" ? .green : .orange
        let rel = u.lastLogin?.relativeDutch()
        let loginValue = rel.map { $0.replacingOccurrences(of: " geleden", with: "") } ?? "Nooit"
        let loginLabel = rel.map { $0.hasSuffix(" geleden") ? "geleden ingelogd" : "ingelogd" } ?? "ingelogd"
        return Section {
            MetricGrid([
                MetricTile(pwValue, label: pwLabel, tint: pwTint, systemImage: "key.fill", labelLines: 1),
                MetricTile(u.passkeys > 1 ? "\(u.passkeys)" : (u.passkeys == 1 ? "Ja" : "Nee"),
                           label: u.passkeys > 1 ? "passkeys" : "passkey",
                           tint: u.passkeys > 0 ? .green : nil, systemImage: "person.badge.key.fill", labelLines: 1),
                MetricTile(loginValue, label: loginLabel, tint: u.lastLogin == nil ? .orange : nil,
                           systemImage: "clock.fill", labelLines: 1),
            ], columns: 3)
            .metricGridRow()
        }
    }

    @ViewBuilder private func appsSection(_ u: GBUser) -> some View {
        Section("Kan bij") {
            if let apps = u.apps {
                if apps.isEmpty {
                    Text("Nog nergens toegang.").foregroundStyle(.secondary)
                }
                ForEach(apps) { a in
                    HStack(spacing: 12) {
                        GBAppIcon(slug: a.slug, name: a.name, url: a.url)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.name)
                            Text(u.accountText(a, options: store.accessOptions)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .contextMenu {
                        if let url = URL(string: a.url), !a.url.isEmpty {
                            Button("Open \(a.name)", systemImage: "safari") { openURL(url) }
                        }
                    }
                }
            } else {
                HStack { ProgressView(); Text("Laden…").foregroundStyle(.secondary) }
            }
        }
    }

    private func extraRow(_ u: GBUser, _ opt: GBAccessOption) -> some View {
        let field = opt.needs ?? ""
        return VStack(alignment: .leading, spacing: 4) {
            LabeledContent("\(opt.label)-gebruiker") {
                TextField("gebruikersnaam", text: Binding(get: { extraEdits[field] ?? "" },
                                                          set: { extraEdits[field] = $0 }))
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { setExtra(opt, extraEdits[field] ?? "", turnOn: false) }
                    .disabled(patching)
            }
            Text("Moet al bestaan in \(opt.label); daar wordt diegene mee ingelogd.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .padding(.leading, 44)
    }

    @ViewBuilder private func detailsForm(_ u: GBUser) -> some View {
        let changed = editName.trimmingCharacters(in: .whitespaces) != u.name
            || editEmail.trimmingCharacters(in: .whitespaces).lowercased() != u.email
        Section("Gegevens") {
            LabeledContent("Naam") {
                TextField("Naam", text: $editName)
                    .multilineTextAlignment(.trailing)
                    .textContentType(.name)
            }
            LabeledContent("E-mail") {
                TextField("E-mail", text: $editEmail, prompt: Text(verbatim: "naam@example.com"))
                    .textContentType(.emailAddress)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            if changed {
                Button("Opslaan") {
                    Task {
                        patching = true
                        await store.patch(pk, GBPatchBody(name: editName, email: editEmail), ok: "Opgeslagen", api: api)
                        patching = false
                    }
                }
                .disabled(patching || editName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    @ViewBuilder private func activitySection(_ u: GBUser) -> some View {
        Section("Recente activiteit") {
            if let acts = u.activity {
                if acts.isEmpty { Text("Nog geen activiteit.").foregroundStyle(.secondary) }
                ForEach(Array(acts.enumerated()), id: \.offset) { _, e in
                    let s = Self.activityStyle(e)
                    HStack(spacing: 12) {
                        Image(systemName: s.icon)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(s.color.gradient, in: RoundedRectangle(cornerRadius: DS.iconTileRadius, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.text)
                            Text([e.at?.fullDutch(), e.place].compactMap { $0 }.joined(separator: " · "))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                HStack { ProgressView(); Text("Laden…").foregroundStyle(.secondary) }
            }
        }
    }

    static func activityStyle(_ e: GBActivity) -> (icon: String, color: Color, text: String) {
        switch e.action {
        case "login": return ("arrow.right.to.line", .green, "Ingelogd")
        case "login_failed": return ("xmark", .red, "Inloggen mislukt (verkeerd wachtwoord)")
        case "authorize_application": return ("checkmark", .blue, "Opende \(e.app ?? "een app")")
        case "password_set": return ("key.fill", .indigo, "Wachtwoord ingesteld")
        case "logout": return ("arrow.left.to.line", .gray, "Uitgelogd")
        default: return ("circle", .gray, e.action)
        }
    }

    private func dangerSection(_ u: GBUser) -> some View {
        Section {
            Button {
                Task {
                    patching = true
                    await store.patch(pk, GBPatchBody(isActive: !u.isActive),
                                      ok: u.isActive ? "Account staat uit: inloggen kan niet meer" : "Account staat weer aan", api: api)
                    patching = false
                }
            } label: {
                Label(u.isActive ? "Account uitzetten" : "Account weer aanzetten",
                      systemImage: u.isActive ? "person.slash" : "person.crop.circle.badge.checkmark")
            }
            .disabled(patching)
            Button(role: .destructive) {
                confirmDelete = true
            } label: {
                Label(deleting ? "Verwijderen…" : "Verwijderen", systemImage: "trash")
            }
            .disabled(deleting)
        } footer: {
            Text("Uitzetten blokkeert inloggen tijdelijk; verwijderen kan niet worden teruggedraaid.")
        }
    }

    // MARK: acties

    private func send(_ u: GBUser, kind: String, mail: Bool) {
        Task {
            sending = mail
            await store.sendLink(pk, kind: kind, mail: mail, api: api)
            sending = nil
        }
    }

    private func toggle(_ u: GBUser, _ opt: GBAccessOption, _ on: Bool) {
        var keys = pendingAccess ?? Set(u.access)
        if opt.needsExtraField && on && u.extraValue(opt.needs) == nil {
            extraPrompt = ""
            askExtra = opt
            return
        }
        if on { keys.insert(opt.key) } else { keys.remove(opt.key) }
        Haptics.selection()
        pendingAccess = keys
        Task {
            patching = true
            await store.patch(pk, GBPatchBody(access: Array(keys)), ok: "\(opt.label) \(on ? "aangezet" : "uitgezet")", api: api)
            pendingAccess = nil
            patching = false
        }
    }

    private func setExtra(_ opt: GBAccessOption, _ value: String, turnOn: Bool) {
        let v = value.trimmingCharacters(in: .whitespaces).lowercased()
        guard !v.isEmpty, let field = opt.needs, !field.isEmpty, let u = store.user(pk) else { return }
        var keys = pendingAccess ?? Set(u.access)
        if turnOn { keys.insert(opt.key) }
        pendingAccess = keys
        Task {
            patching = true
            await store.patch(pk, GBPatchBody(access: Array(keys), extra: GBExtraField(key: field, value: v)),
                              ok: "\(opt.label): inloggen als “\(v)”", api: api)
            pendingAccess = nil
            patching = false
        }
    }

    private func delete() async {
        deleting = true
        // store.delete haalt dit scherm zelf uit het navigatiepad
        _ = await store.delete(pk, api: api)
        deleting = false
    }
}
