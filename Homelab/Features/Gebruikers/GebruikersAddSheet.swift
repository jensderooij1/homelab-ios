import SwiftUI

/// "Persoon toevoegen": naam, e-mail, gebruikersnaam, toegang en uitnodiging (mail + link of alleen link).
struct GBAddUserSheet: View {
    @Environment(APIClient.self) private var api
    @Environment(GBStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private enum Field: Hashable { case name, email, username, extra(String) }

    @State private var name = ""
    @State private var email = ""
    @State private var username = ""
    @State private var access: Set<String> = []
    @State private var accessTouched = false
    /// Extra velden (`GBAccessOption.needs`), per veldnaam.
    @State private var extraValues: [String: String] = [:]
    @State private var invite = "mail"
    @State private var error: String?
    @State private var saving = false
    @State private var result: GBLinkPresentation?
    @FocusState private var focus: Field?

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespaces) }
    private var canSave: Bool { !trimmedName.isEmpty && !trimmedEmail.isEmpty && !saving }

    var body: some View {
        NavigationStack {
            Group {
                if let result {
                    GBLinkResultContent(presentation: result) {
                        dismiss()
                        store.path = [result.pk]
                    }
                    .navigationTitle(result.title)
                    .sheetToolbar(cancel: { dismiss() })
                } else {
                    form
                        .navigationTitle("Persoon toevoegen")
                        .sheetToolbar(cancel: { dismiss() }, confirm: { Task { await submit() } }, confirmDisabled: !canSave)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(saving)
        .onAppear(perform: applyDefaultAccess)
        .onChange(of: store.accessOptions.map(\.key)) { _, _ in applyDefaultAccess() }
    }

    /// Standaard aan: de eerste app met een eigen account (de backend zet de belangrijkste vooraan).
    private func applyDefaultAccess() {
        guard !accessTouched, access.isEmpty,
              let first = store.accessOptions.first(where: { $0.cat == "own" && !$0.isAdminVariant }) else { return }
        access = [first.key]
    }

    private var form: some View {
        Form {
            Section {
                LabeledContent("Naam") {
                    TextField("Naam", text: $name, prompt: Text("bijv. Sam"))
                        .multilineTextAlignment(.trailing)
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        .focused($focus, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focus = .email }
                }
                LabeledContent("E-mail") {
                    TextField("E-mail", text: $email, prompt: Text(verbatim: "naam@example.com"))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focus = .username }
                }
                LabeledContent("Gebruikersnaam") {
                    TextField("Gebruikersnaam", text: $username, prompt: Text("automatisch"))
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .username)
                        .submitLabel(.done)
                }
            } footer: {
                Text("Met de gebruikersnaam (of met het e-mailadres) logt diegene in. Leeg laten: hij wordt gemaakt uit de naam.")
            }

            GBAccessSections(options: store.accessOptions, selected: access, disabled: saving,
                             onToggle: { opt, on in
                                 Haptics.selection()
                                 accessTouched = true
                                 if on { access.insert(opt.key) } else { access.remove(opt.key) }
                                 if on, let f = opt.needs, !f.isEmpty, (extraValues[f] ?? "").isEmpty { focus = .extra(f) }
                             },
                             extra: { opt in opt.needsExtraField ? AnyView(extraField(opt)) : nil },
                             header: "Toegang")

            Section {
                Picker("Uitnodiging", selection: $invite) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mail + link")
                        Text("\(AppConfig.ssoName) mailt een uitnodiging; je krijgt de link ook zelf").font(.footnote).foregroundStyle(.secondary)
                    }
                    .tag("mail")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Alleen link")
                        Text("Je stuurt de link zelf, bijv. via WhatsApp").font(.footnote).foregroundStyle(.secondary)
                    }
                    .tag("link")
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Uitnodiging")
            } footer: {
                Text("Met de link stelt diegene zelf een wachtwoord in. De link werkt 7 dagen en maar één keer.")
            }

            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            if saving {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(invite == "mail" ? "Toevoegen en mailen…" : "Toevoegen…").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func extraField(_ opt: GBAccessOption) -> some View {
        let f = opt.needs ?? ""
        return VStack(alignment: .leading, spacing: 4) {
            TextField("\(opt.label)-gebruiker", text: Binding(get: { extraValues[f] ?? "" }, set: { extraValues[f] = $0 }),
                      prompt: Text("\(opt.label)-gebruiker"))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .extra(f))
            Text("Moet al bestaan in \(opt.label); daar wordt diegene mee ingelogd.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .padding(.leading, 44)
    }

    private func submit() async {
        guard canSave else {
            error = "Vul een naam en e-mailadres in."
            return
        }
        var extras: [GBExtraField] = []
        for opt in store.accessOptions where access.contains(opt.key) {
            guard let f = opt.needs, !f.isEmpty, !extras.contains(where: { $0.key == f }) else { continue }
            let v = (extraValues[f] ?? "").trimmingCharacters(in: .whitespaces).lowercased()
            if v.isEmpty {
                error = "Vul de \(opt.label)-gebruiker in."
                Haptics.error()
                return
            }
            extras.append(GBExtraField(key: f, value: v))
        }
        error = nil
        saving = true
        defer { saving = false }
        let u = username.trimmingCharacters(in: .whitespaces).lowercased()
        let body = GBCreateBody(name: trimmedName, email: trimmedEmail, username: u.isEmpty ? nil : u,
                                access: store.accessOptions.map(\.key).filter { access.contains($0) },
                                extra: extras, invite: invite)
        do {
            let r: GBCreateResponse = try await api.send(.post, "/api/users", body: body)
            store.details[r.user.pk] = r.user
            Haptics.success()
            store.show("\(r.user.name) is toegevoegd")
            Task { await store.load(api) }
            if let link = r.link {
                withAnimation { result = GBLinkPresentation(pk: r.user.pk, name: r.user.name, kind: "invite", result: link,
                                                              appName: store.mainAppName(access: access)) }
            } else {
                dismiss()
                store.path = [r.user.pk]
            }
        } catch is CancellationError {
        } catch {
            Haptics.error()
            self.error = error.localizedDescription
        }
    }
}
