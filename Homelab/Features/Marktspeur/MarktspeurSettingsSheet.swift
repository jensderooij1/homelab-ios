import SwiftUI
import UIKit

/// Instellingen: Claude-account (inloggen/testen/uitloggen), standaardlocatie, model, denkniveau,
/// e-mail via SMTP (+ testmail), webhook en app-adres.
struct MSSettingsSheet: View {
    var onChange: (MSSettings) -> Void

    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var state: Loadable<MSSettings> = .idle
    @State private var zipCode = ""
    @State private var model = ""
    @State private var effort = "medium"
    @State private var smtpFrom = ""
    @State private var smtpUser = ""
    @State private var smtpPassword = ""
    @State private var testTo = ""
    @State private var webhook = ""
    @State private var appURL = ""
    @State private var saving = false
    @State private var testingMail = false
    @State private var toast: MSToast?

    // Claude-login
    @State private var loginURL: URL?
    @State private var loginCode = ""
    @State private var loginBusy = false
    @State private var accountMessage: String?
    @State private var accountMessageIsError = false
    @State private var showTokenField = false
    @State private var manualToken = ""
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            LoadableView(state, retry: load) { st in
                form(st)
            }
            .navigationTitle("Instellingen")
            .navigationBarTitleDisplayMode(.inline)
            .sheetToolbar(cancel: { dismiss() }, confirm: { Task { await save() } },
                          confirmDisabled: saving || state.value == nil)
            .task { await load() }
            .confirmationDialog("Uitloggen? Zoekrondes stoppen met analyseren tot je opnieuw inlogt.",
                                isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Uitloggen", role: .destructive) { Task { await logout() } }
            }
            .msToast($toast)
        }
    }

    // MARK: Formulier

    @ViewBuilder
    private func form(_ st: MSSettings) -> some View {
        Form {
            accountSection(st)

            Section {
                LabeledContent("Standaardpostcode") {
                    TextField("Standaardpostcode", text: $zipCode, prompt: Text("1234AB"))
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }
                Picker("Model", selection: $model) {
                    ForEach(st.models.isEmpty ? [model] : st.models, id: \.self) { m in
                        Text(MSSettings.modelLabels[m] ?? m).tag(m)
                    }
                }
            } header: {
                Text("Zoeken")
            }

            Section {
                Picker("Denkniveau", selection: $effort) {
                    ForEach(st.efforts.isEmpty ? [effort] : st.efforts, id: \.self) { e in
                        Text(MSSettings.effortLabels[e] ?? e).tag(e)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Denkniveau")
            } footer: {
                Text("Hoger is grondiger, maar trager en telt zwaarder mee voor je abonnementslimiet.")
            }

            Section {
                LabeledContent("Afzender") {
                    TextField("Afzender", text: $smtpFrom, prompt: Text(verbatim: "Marktspeur <info@example.com>"))
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                LabeledContent("Login") {
                    TextField("Login", text: $smtpUser, prompt: Text(verbatim: "jij@example.com"))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                LabeledContent("Wachtwoord") {
                    SecureField(st.hasSmtpPassword ? "•••••••• opgeslagen" : "app-specifiek wachtwoord", text: $smtpPassword)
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
                TextField("Testmail", text: $testTo, prompt: Text(verbatim: "Ontvanger, bijv. naam@example.com"))
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button {
                    Task { await sendTest() }
                } label: {
                    HStack {
                        Label("Stuur testmail", systemImage: "paperplane")
                        if testingMail { Spacer(); ProgressView() }
                    }
                }
                .disabled(testingMail || testTo.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: {
                Text("Testmail")
            } footer: {
                Text("Bewaart eerst de e-mailinstellingen hierboven en stuurt dan een testmail.")
            }

            Section {
                TextField("https://automation.example.com/api/webhook/marktspeur", text: $webhook)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: {
                Text("Webhook voor meldingen")
            } footer: {
                Text("Ontvangt een JSON-bericht (title, message, url) bij een nieuwe #1 of een nieuwe advertentie in de top. Bijvoorbeeld een webhook van je domotica voor een pushmelding.")
            }

            Section {
                TextField("https://dashboard.example.com/marktspeur", text: $appURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: {
                Text("Adres van deze app")
            } footer: {
                Text("Voor de link in meldingen.")
            }
        }
        .disabled(saving)
    }

    // MARK: Claude-account

    @ViewBuilder
    private func accountSection(_ st: MSSettings) -> some View {
        Section {
            if st.loggedIn {
                LabeledContent("Claude-account") { StatusBadge("Verbonden", kind: .ok, systemImage: "checkmark.circle.fill") }
                Button {
                    Task { await check() }
                } label: {
                    HStack {
                        Label("Test verbinding", systemImage: "antenna.radiowaves.left.and.right")
                        if loginBusy { Spacer(); ProgressView() }
                    }
                }
                .disabled(loginBusy)
                if st.tokenSource == "db" {
                    Button("Uitloggen", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        confirmLogout = true
                    }
                }
            } else if let url = loginURL {
                Button {
                    openURL(url)
                } label: {
                    Label("1. Open de inlogpagina", systemImage: "arrow.up.right.square")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("2. Plak de code die je na het inloggen krijgt").font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        TextField("Code van claude.ai", text: $loginCode)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        PasteButton(payloadType: String.self) { strings in
                            if let s = strings.first { loginCode = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                        }
                        .labelStyle(.iconOnly)
                        .buttonBorderShape(.capsule)
                    }
                }
                Button {
                    Task { await submitCode() }
                } label: {
                    HStack {
                        Text(loginBusy ? "Inloggen…" : "Bevestig")
                        if loginBusy { Spacer(); ProgressView() }
                    }
                }
                .disabled(loginBusy || loginCode.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Opnieuw beginnen", role: .cancel) { loginURL = nil; loginCode = "" }
                    .font(.footnote)
            } else {
                Button {
                    Task { await startLogin() }
                } label: {
                    HStack {
                        Label(loginBusy ? "Even geduld…" : "Inloggen met Claude", systemImage: "person.badge.key")
                        if loginBusy { Spacer(); ProgressView() }
                    }
                }
                .disabled(loginBusy)
                DisclosureGroup("Liever zelf een token plakken?", isExpanded: $showTokenField) {
                    Text("Draai `claude setup-token` op een computer met Claude Code en plak het token (sk-ant-oat…) hier.")
                        .font(.footnote).foregroundStyle(.secondary)
                    SecureField("sk-ant-oat01-…", text: $manualToken)
                    Button("Token bewaren") { Task { await saveToken() } }
                        .disabled(manualToken.trimmingCharacters(in: .whitespaces).isEmpty || loginBusy)
                }
            }
        } header: {
            Text("Claude-account")
        } footer: {
            if let msg = accountMessage {
                Text(msg).foregroundStyle(accountMessageIsError ? Color.red : Color.secondary)
            } else if st.loggedIn {
                Text(st.tokenSource == "env"
                     ? "Ingelogd via de omgevingsvariabele CLAUDE_CODE_OAUTH_TOKEN."
                     : "Claude draait via je eigen abonnement. Het token is een jaar geldig en blijft op deze server.")
            } else {
                Text("Je logt in op claude.ai met je eigen abonnement (Pro of Max). Er is geen API-key nodig.")
            }
        }
    }

    // MARK: Laden & bewaren

    private func apply(_ st: MSSettings, fields: Bool) {
        state = .loaded(st)
        onChange(st)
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

    private func load() async {
        state.beginLoading()
        do {
            apply(MSSettings(try await api.getJSON("/api/settings")), fields: true)
        } catch { state.fail(error) }
    }

    /// Alleen de accountstatus verversen, zonder de (mogelijk gewijzigde) velden te overschrijven.
    private func refreshAccount(_ v: JSONValue?) async {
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

    private func save() async {
        var body = mailFields
        body["postcode"] = .string(zipCode.trimmingCharacters(in: .whitespaces))
        if !model.isEmpty { body["model"] = .string(model) }
        body["effort"] = .string(effort)
        body["webhook_url"] = .string(webhook.trimmingCharacters(in: .whitespaces))
        body["app_url"] = .string(appURL.trimmingCharacters(in: .whitespaces))
        saving = true
        defer { saving = false }
        do {
            let v: JSONValue = try await api.send(.put, "/api/settings", body: JSONValue.object(body))
            apply(MSSettings(v), fields: false)
            Haptics.success()
            dismiss()
        } catch { toast = .error(error) }
    }

    private func sendTest() async {
        let to = testTo.trimmingCharacters(in: .whitespaces)
        guard !to.isEmpty else { return }
        testingMail = true
        defer { testingMail = false }
        do {
            let v: JSONValue = try await api.send(.put, "/api/settings", body: JSONValue.object(mailFields))
            apply(MSSettings(v), fields: false)
            smtpPassword = ""
            let _: JSONValue = try await api.send(.post, "/api/mail/test", body: JSONValue.object(["to": .string(to)]))
            toast = MSToast(text: "Testmail verstuurd naar \(to)")
        } catch { toast = .error(error) }
    }

    private func setMessage(_ text: String?, error: Bool = false) {
        accountMessage = text
        accountMessageIsError = error
    }

    private func startLogin() async {
        loginBusy = true
        defer { loginBusy = false }
        setMessage(nil)
        do {
            let v: JSONValue = try await api.send(.post, "/api/claude/login")
            guard let s = v["url"]?.string, let url = URL(string: s) else {
                throw APIError.decoding("Geen inlog-URL ontvangen")
            }
            withAnimation { loginURL = url }
            openURL(url)
        } catch { toast = .error(error) }
    }

    private func submitCode() async {
        let code = loginCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { toast = MSToast(text: "Plak eerst de code.", isError: true); return }
        loginBusy = true
        defer { loginBusy = false }
        do {
            let v: JSONValue = try await api.send(.post, "/api/claude/login/code", body: JSONValue.object(["code": .string(code)]))
            withAnimation { loginURL = nil; loginCode = "" }
            await refreshAccount(v)
            toast = MSToast(text: "Ingelogd met Claude")
        } catch { toast = .error(error) }
    }

    private func check() async {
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

    private func logout() async {
        do {
            let v: JSONValue = try await api.send(.post, "/api/claude/logout")
            setMessage(nil)
            await refreshAccount(v)
            toast = MSToast(text: "Uitgelogd")
        } catch { toast = .error(error) }
    }

    private func saveToken() async {
        loginBusy = true
        defer { loginBusy = false }
        do {
            let v: JSONValue = try await api.send(.put, "/api/settings",
                                                  body: JSONValue.object(["claude_token": .string(manualToken.trimmingCharacters(in: .whitespaces))]))
            manualToken = ""
            showTokenField = false
            await refreshAccount(v)
            toast = MSToast(text: "Token bewaard")
        } catch { toast = .error(error) }
    }
}
