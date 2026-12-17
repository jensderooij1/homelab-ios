import SwiftUI

/// "Mail voor uitnodigingen": status van het app-wachtwoord van de mailserver in de SSO-provider, en een nieuw
/// instellen (de backend test het eerst bij de mailserver en slaat het pas op als het werkt).
struct GBMailSheet: View {
    @Environment(APIClient.self) private var api
    @Environment(GBStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var info: GBMailState?
    @State private var infoError: String?
    @State private var password = ""
    @State private var error: String?
    @State private var saving = false
    @State private var done = false
    @FocusState private var focused: Bool

    private var cleaned: String { password.filter { !$0.isWhitespace } }
    private var canSave: Bool { cleaned.count >= 16 && !saving }

    var body: some View {
        NavigationStack {
            Group {
                if done {
                    ScrollView {
                        VStack(spacing: 20) {
                            GBHero(systemImage: "checkmark", tint: .green, title: "Mail werkt weer",
                                   text: "De mailserver accepteert het nieuwe wachtwoord en het staat in \(AppConfig.ssoName). Uitnodigingen en resets worden weer gemaild.")
                            Button { dismiss() } label: { Text("Klaar").frame(maxWidth: .infinity) }
                                .buttonStyle(.glassProminent)
                                .controlSize(.large)
                        }
                        .padding(20)
                    }
                    .background(Color(.systemGroupedBackground))
                    .sheetToolbar(cancel: { dismiss() })
                } else {
                    form
                        .sheetToolbar(cancel: { dismiss() }, confirm: { Task { await save() } }, confirmDisabled: !canSave)
                }
            }
            .navigationTitle("Mail voor uitnodigingen")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(saving)
        .task { await loadInfo() }
    }

    private var form: some View {
        let state = info ?? store.mail
        let s = state.status
        return Form {
            Section {
                GBHero(systemImage: s.tone == .ok ? "checkmark" : "exclamationmark",
                       tint: s.tone == .ok ? .green : .orange, title: s.label, text: s.sub)
                    .listRowBackground(Color.clear)
            }

            Section("Huidige instellingen") {
                if let host = state.host { LabeledContent("Mailserver", value: host) }
                if let user = state.username, !user.isEmpty { LabeledContent("Account", value: user) }
                if let from = state.from, !from.isEmpty { LabeledContent("Afzender", value: from) }
                if let at = state.passwordSetAt { LabeledContent("Wachtwoord ingesteld", value: at.fullDutch()) }
                if let at = state.at, let last = state.last {
                    LabeledContent("Laatste mail", value: "\(last == "sent" ? "verstuurd" : last == "unconfirmed" ? "niet bevestigd" : last) · \(at.relativeDutch())")
                }
                if info == nil && infoError == nil {
                    HStack { ProgressView(); Text("Controleren…").foregroundStyle(.secondary) }
                }
                if let infoError {
                    Label(infoError, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.footnote)
                }
            }

            Section("Nieuw app-wachtwoord instellen") {
                step(1) {
                    Text("Open de beveiligingsinstellingen van het mailaccount bij je provider → **App-specifieke wachtwoorden**.")
                }
                step(2) { Text("Maak een nieuw wachtwoord, bijvoorbeeld met de naam “\(AppConfig.ssoName)”, en kopieer het.") }
                step(3) { Text("Plak het hieronder. Homelab test het eerst bij de mailserver en slaat het pas op als het werkt.") }
            }

            Section {
                HStack {
                    TextField("App-wachtwoord", text: $password, prompt: Text(verbatim: "xxxx-xxxx-xxxx-xxxx"))
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit { if canSave { Task { await save() } } }
                        .disabled(saving)
                    PasteButton(payloadType: String.self) { strings in
                        if let s = strings.first { password = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
                }
            } header: {
                Text("App-specifiek wachtwoord")
            } footer: {
                Text("Tik op ✓ om te testen en op te slaan. Wordt alleen in \(AppConfig.ssoName) opgeslagen; Homelab bewaart het niet.")
            }

            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            }

            if saving {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Testen bij de mailserver…").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func step<C: View>(_ n: Int, @ViewBuilder _ text: () -> C) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: Circle())
            text().font(.subheadline)
        }
    }

    private func loadInfo() async {
        do {
            let m: GBMailState = try await api.get("/api/users-mail")
            info = m
            infoError = nil
            store.updateMail(m)
        } catch is CancellationError {
        } catch {
            infoError = "Kon de mailinstellingen niet ophalen: \(error.localizedDescription)"
        }
    }

    private func save() async {
        guard canSave else { return }
        error = nil
        saving = true
        defer { saving = false }
        do {
            let m: GBMailState = try await api.send(.put, "/api/users-mail", body: GBMailBody(password: cleaned))
            info = m
            store.updateMail(m)
            password = ""
            Haptics.success()
            withAnimation { done = true }
            Task { await store.load(api) }
        } catch is CancellationError {
        } catch {
            Haptics.error()
            self.error = error.localizedDescription
        }
    }
}
