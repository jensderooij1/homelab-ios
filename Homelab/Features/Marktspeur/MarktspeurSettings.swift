import SwiftUI
import UIKit

/// Marktspeur-instellingen (`/api/settings`), getoond als subpagina's van Instellingen:
/// Claude-account, Zoeken (postcode, model, denkniveau), E-mail (SMTP + testmail) en Meldingen
/// (webhook + app-adres). Eén model, gedeeld door de pagina's; elke pagina bewaart alleen zijn eigen velden.
@Observable @MainActor
final class MSSettingsModel {
    var state: Loadable<MSSettings> = .idle
    var toast: MSToast?

    // Velden
    var zipCode = ""
    var model = ""
    var effort = "medium"
    var smtpFrom = ""
    var smtpUser = ""
    var smtpPassword = ""
    var testTo = ""
    var webhook = ""
    var appURL = ""
    var saving = false
    var testingMail = false

    // Claude-login
    var loginURL: URL?
    var loginCode = ""
    var loginBusy = false
    var accountMessage: String?
    var accountMessageIsError = false
    var showTokenField = false
    var manualToken = ""

    var settings: MSSettings? { state.value }

    enum Part { case search, mail, notify }

    func apply(_ st: MSSettings, fields: Bool) {
        state = .loaded(st)
        guard fields else { return }
        zipCode = st.zipCode
        model = st.model
        effort = st.effort
        smtpFrom = st.smtpFrom
        smtpUser = st.smtpUser
        smtpPassword = ""
        webhook = st.webhookURL
        appURL = st.appURL
    }

    func load(_ api: APIClient) async {
        state.beginLoading()
        do {
            apply(MSSettings(try await api.getJSON("/api/settings")), fields: true)
        } catch { state.fail(error) }
    }

    /// Velden van een pagina terugzetten naar de bewaarde waarden (bij openen, zodat niet-bewaarde
    /// wijzigingen van een eerder bezoek niet blijven hangen).
    func reset(_ part: Part) {
        guard let st = settings else { return }
        switch part {
        case .search: zipCode = st.zipCode; model = st.model; effort = st.effort
        case .mail: smtpFrom = st.smtpFrom; smtpUser = st.smtpUser; smtpPassword = ""
        case .notify: webhook = st.webhookURL; appURL = st.appURL
        }
    }

    func changed(_ part: Part) -> Bool {
        guard let st = settings else { return false }
        switch part {
        case .search: return zipCode != st.zipCode || model != st.model || effort != st.effort
        case .mail: return smtpFrom != st.smtpFrom || smtpUser != st.smtpUser || !smtpPassword.isEmpty
        case .notify: return webhook != st.webhookURL || appURL != st.appURL
        }
    }

    /// Alleen de accountstatus verversen, zonder de (mogelijk gewijzigde) velden te overschrijven.
    private func refreshAccount(_ v: JSONValue?, api: APIClient) async {
        if let v, v["logged_in"] != nil {
            apply(MSSettings(v), fields: false)
        } else if let v = try? await api.getJSON("/api/settings") {
            apply(MSSettings(v), fields: false)
        }
    }

    private var mailFields: [String: JSONValue] {
        var d: [String: JSONValue] = [
            "smtp_from": .string(smtpFrom.trimmingCharacters(in: .whitespaces)),
            "smtp_user": .string(smtpUser.trimmingCharacters(in: .whitespaces)),
        ]
        if !smtpPassword.trimmingCharacters(in: .whitespaces).isEmpty { d["smtp_password"] = .string(smtpPassword) }
        return d
    }

    /// Bewaart de velden van één pagina. `true` bij succes.
    func save(_ part: Part, api: APIClient) async -> Bool {
        var body: [String: JSONValue]
        switch part {
        case .search:
            body = ["postcode": .string(zipCode.trimmingCharacters(in: .whitespaces)), "effort": .string(effort)]
            if !model.isEmpty { body["model"] = .string(model) }
        case .mail:
            body = mailFields
        case .notify:
            body = ["webhook_url": .string(webhook.trimmingCharacters(in: .whitespaces)),
                    "app_url": .string(appURL.trimmingCharacters(in: .whitespaces))]
        }
        saving = true
        defer { saving = false }
        do {
            let v: JSONValue = try await api.send(.put, "/api/settings", body: JSONValue.object(body))
            if v["logged_in"] != nil { apply(MSSettings(v), fields: false) } else { await refreshAccount(nil, api: api) }
            if part == .mail { smtpPassword = "" }
            // Demomodus/oud antwoord: de bewaarde waarden zijn wat we net stuurden.
            reset(part)
            Haptics.success()
            return true
        } catch {
            toast = .error(error)
            return false
        }
    }

    func sendTest(_ api: APIClient) async {
        let to = testTo.trimmingCharacters(in: .whitespaces)
        guard !to.isEmpty else { return }
        testingMail = true
        defer { testingMail = false }
        do {
            let v: JSONValue = try await api.send(.put, "/api/settings", body: JSONValue.object(mailFields))
            if v["logged_in"] != nil { apply(MSSettings(v), fields: false) }
            smtpPassword = ""
            let _: JSONValue = try await api.send(.post, "/api/mail/test", body: JSONValue.object(["to": .string(to)]))
            toast = MSToast(text: "Testmail verstuurd naar \(to)")
        } catch { toast = .error(error) }
    }

    private func setMessage(_ text: String?, error: Bool = false) {
        accountMessage = text
        accountMessageIsError = error
    }

    func startLogin(_ api: APIClient, open: (URL) -> Void) async {
        loginBusy = true
        defer { loginBusy = false }
        setMessage(nil)
        do {
            let v: JSONValue = try await api.send(.post, "/api/claude/login")
            guard let s = v["url"]?.string, let url = URL(string: s) else {
                throw APIError.decoding("Geen inlog-URL ontvangen")
            }
            withAnimation { loginURL = url }
            open(url)
        } catch { toast = .error(error) }
    }

    func submitCode(_ api: APIClient) async {
        let code = loginCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { toast = MSToast(text: "Plak eerst de code.", isError: true); return }
        loginBusy = true
        defer { loginBusy = false }
        do {
            let v: JSONValue = try await api.send(.post, "/api/claude/login/code", body: JSONValue.object(["code": .string(code)]))
            withAnimation { loginURL = nil; loginCode = "" }
            await refreshAccount(v, api: api)
            toast = MSToast(text: "Ingelogd met Claude")
        } catch { toast = .error(error) }
    }

    func check(_ api: APIClient) async {
        loginBusy = true
        defer { loginBusy = false }
        setMessage("Bezig met testen…")
        do {
            let v: JSONValue = try await api.send(.post, "/api/claude/check")
            let secs = (v["duration_ms"]?.double ?? 0) / 1000
            setMessage("Werkt! Antwoord in \(secs.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "nl_NL")))) s.")
            Haptics.success()
        } catch {
            setMessage(error.localizedDescription, error: true)
            Haptics.error()
        }
    }

    func logout(_ api: APIClient) async {
        do {
            let v: JSONValue = try await api.send(.post, "/api/claude/logout")
            setMessage(nil)
            await refreshAccount(v, api: api)
            toast = MSToast(text: "Uitgelogd")
        } catch { toast = .error(error) }
    }

    func saveToken(_ api: APIClient) async {
        loginBusy = true
        defer { loginBusy = false }
        do {
            let v: JSONValue = try await api.send(.put, "/api/settings",
                                                  body: JSONValue.object(["claude_token": .string(manualToken.trimmingCharacters(in: .whitespaces))]))
            manualToken = ""
            showTokenField = false
            await refreshAccount(v, api: api)
            toast = MSToast(text: "Token bewaard")
        } catch { toast = .error(error) }
    }
}

// MARK: - Pagina's

/// Gemeenschappelijke omlijsting: laden, foutmelding, toast.
private struct MSSettingsPage<Content: View>: View {
    @Bindable var model: MSSettingsModel
    let title: String
    @ViewBuilder var content: (MSSettings) -> Content
    @Environment(APIClient.self) private var api

    var body: some View {
        LoadableView(model.state, retry: { await model.load(api) }) { st in
            content(st)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { if model.state.value == nil { await model.load(api) } }
        .msToast($model.toast)
    }
}

/// Claude-account: inloggen (inlogpagina + code, of zelf een token), verbinding testen, uitloggen.
struct MSClaudeSettingsView: View {
    @Bindable var model: MSSettingsModel
    @Environment(APIClient.self) private var api
    @Environment(\.openURL) private var openURL
    @State private var confirmLogout = false

    var body: some View {
        MSSettingsPage(model: model, title: "Claude-account") { st in
            Form { section(st) }
        }
        .confirmationDialog("Uitloggen? Zoekrondes stoppen met analyseren tot je opnieuw inlogt.",
                            isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Uitloggen", role: .destructive) { Task { await model.logout(api) } }
        }
    }

    @ViewBuilder
    private func section(_ st: MSSettings) -> some View {
        Section {
            if st.loggedIn {
                LabeledContent("Status") { StatusBadge("Verbonden", kind: .ok, systemImage: "checkmark.circle.fill") }
                Button {
                    Task { await model.check(api) }
                } label: {
                    HStack {
                        Label("Test verbinding", systemImage: "antenna.radiowaves.left.and.right")
                        if model.loginBusy { Spacer(); ProgressView() }
                    }
                }
                .disabled(model.loginBusy)
                if st.tokenSource == "db" {
                    Button("Uitloggen", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        confirmLogout = true
                    }
                }
            } else if let url = model.loginURL {
                Button {
                    openURL(url)
                } label: {
                    Label("1. Open de inlogpagina", systemImage: "arrow.up.right.square")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("2. Plak de code die je na het inloggen krijgt").font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        TextField("Code van claude.ai", text: $model.loginCode)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        PasteButton(payloadType: String.self) { strings in
                            if let s = strings.first { model.loginCode = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                        }
                        .labelStyle(.iconOnly)
                        .buttonBorderShape(.capsule)
                    }
                }
                Button {
                    Task { await model.submitCode(api) }
                } label: {
                    HStack {
                        Text(model.loginBusy ? "Inloggen…" : "Bevestig")
                        if model.loginBusy { Spacer(); ProgressView() }
                    }
                }
                .disabled(model.loginBusy || model.loginCode.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Opnieuw beginnen", role: .cancel) { model.loginURL = nil; model.loginCode = "" }
                    .font(.footnote)
            } else {
                Button {
                    Task { await model.startLogin(api) { openURL($0) } }
                } label: {
                    HStack {
                        Label(model.loginBusy ? "Even geduld…" : "Inloggen met Claude", systemImage: "person.badge.key")
                        if model.loginBusy { Spacer(); ProgressView() }
                    }
                }
                .disabled(model.loginBusy)
                DisclosureGroup("Liever zelf een token plakken?", isExpanded: $model.showTokenField) {
                    Text("Draai `claude setup-token` op een computer met Claude Code en plak het token (sk-ant-oat…) hier.")
                        .font(.footnote).foregroundStyle(.secondary)
                    SecureField("sk-ant-oat01-…", text: $model.manualToken)
                    Button("Token bewaren") { Task { await model.saveToken(api) } }
                        .disabled(model.manualToken.trimmingCharacters(in: .whitespaces).isEmpty || model.loginBusy)
                }
            }
        } footer: {
            if let msg = model.accountMessage {
                Text(msg).foregroundStyle(model.accountMessageIsError ? Color.red : Color.secondary)
            } else if st.loggedIn {
                Text(st.tokenSource == "env"
                     ? "Ingelogd via de omgevingsvariabele CLAUDE_CODE_OAUTH_TOKEN."
                     : "Claude beoordeelt de advertenties via je eigen abonnement. Het token is een jaar geldig en blijft op de server.")
            } else {
                Text("Je logt in op claude.ai met je eigen abonnement (Pro of Max). Er is geen API-key nodig.")
            }
        }
    }
}

/// Zoeken: standaardpostcode, model en denkniveau.
struct MSSearchSettingsView: View {
    @Bindable var model: MSSettingsModel
    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MSSettingsPage(model: model, title: "Zoeken") { st in
            Form {
                Section {
                    LabeledContent("Standaardpostcode") {
                        TextField("Standaardpostcode", text: $model.zipCode, prompt: Text("1234AB"))
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                    }
                } footer: {
                    Text("Voor zoekopdrachten zonder eigen postcode.")
                }
                Section {
                    Picker("Model", selection: $model.model) {
                        ForEach(st.models.isEmpty ? [model.model] : st.models, id: \.self) { m in
                            Text(MSSettings.modelLabels[m] ?? m).tag(m)
                        }
                    }
                }
                Section {
                    Picker("Denkniveau", selection: $model.effort) {
                        ForEach(st.efforts.isEmpty ? [model.effort] : st.efforts, id: \.self) { e in
                            Text(MSSettings.effortLabels[e] ?? e).tag(e)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Denkniveau")
                } footer: {
                    Text("Hoger is grondiger, maar trager en telt zwaarder mee voor je abonnementslimiet.")
                }
            }
            .disabled(model.saving)
        }
        .confirmToolbar(disabled: !model.changed(.search), busy: model.saving) {
            Task { if await model.save(.search, api: api) { dismiss() } }
        }
        .onAppear { model.reset(.search) }
    }
}

/// E-mail via SMTP (+ testmail).
struct MSMailSettingsView: View {
    @Bindable var model: MSSettingsModel
    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MSSettingsPage(model: model, title: "E-mail") { st in
            Form {
                Section {
                    LabeledContent("Afzender") {
                        TextField("Afzender", text: $model.smtpFrom, prompt: Text(verbatim: "Marktspeur <info@example.com>"))
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    LabeledContent("Login") {
                        TextField("Login", text: $model.smtpUser, prompt: Text(verbatim: "jij@example.com"))
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    LabeledContent("Wachtwoord") {
                        SecureField(st.hasSmtpPassword ? "•••••••• opgeslagen" : "app-specifiek wachtwoord", text: $model.smtpPassword)
                            .multilineTextAlignment(.trailing)
                            .textContentType(.newPassword)
                    }
                    if st.mailConfigured {
                        LabeledContent("Status") { StatusBadge("Ingesteld", kind: .ok) }
                    }
                } header: {
                    Text("E-mail via SMTP")
                } footer: {
                    Text("Gebruik als login je mailadres bij de provider en een app-specifiek wachtwoord uit de beveiligingsinstellingen van dat account. De afzender moet een adres zijn dat je bij die provider mag gebruiken.")
                }

                Section {
                    TextField("Testmail", text: $model.testTo, prompt: Text(verbatim: "Ontvanger, bijv. naam@example.com"))
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button {
                        Task { await model.sendTest(api) }
                    } label: {
                        HStack {
                            Label("Stuur testmail", systemImage: "paperplane")
                            if model.testingMail { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(model.testingMail || model.testTo.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: {
                    Text("Testmail")
                } footer: {
                    Text("Bewaart eerst de e-mailinstellingen hierboven en stuurt dan een testmail.")
                }
            }
            .disabled(model.saving)
        }
        .confirmToolbar(disabled: !model.changed(.mail), busy: model.saving) {
            Task { if await model.save(.mail, api: api) { dismiss() } }
        }
        .onAppear { model.reset(.mail) }
    }
}

/// Meldingen: webhook en adres van de app (voor links in meldingen).
struct MSNotifySettingsView: View {
    @Bindable var model: MSSettingsModel
    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MSSettingsPage(model: model, title: "Meldingen") { _ in
            Form {
                Section {
                    TextField("https://automation.example.com/api/webhook/marktspeur", text: $model.webhook)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: {
                    Text("Webhook")
                } footer: {
                    Text("Ontvangt een JSON-bericht (title, message, url) bij een nieuwe #1 of een nieuwe advertentie in de top. Bijvoorbeeld een webhook van je domotica voor een pushmelding.")
                }

                Section {
                    TextField("https://dashboard.example.com/marktspeur", text: $model.appURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: {
                    Text("Adres van de webversie")
                } footer: {
                    Text("Voor de link in meldingen.")
                }
            }
            .disabled(model.saving)
        }
        .confirmToolbar(disabled: !model.changed(.notify), busy: model.saving) {
            Task { if await model.save(.notify, api: api) { dismiss() } }
        }
        .onAppear { model.reset(.notify) }
    }
}
