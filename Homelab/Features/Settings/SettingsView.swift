import SwiftUI

/// Instellingen: één scherm voor de hele app (sheet, geopend via de avatar rechtsboven op elke tab).
/// Profiel (foto, naam, uitloggen), Marktspeur, Uitnodigingsmail en App. De pagina's per feature staan
/// in hun eigen map (`MSSettingsModel` e.a. in Marktspeur, `GBMailSettingsView` in Gebruikers).
struct SettingsView: View {
    /// Subpagina die meteen wordt geopend (deep link uit een tab).
    var initialRoute: SettingsRoute?

    @Environment(AuthManager.self) private var auth
    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    @State private var path: [SettingsRoute] = []
    @State private var marktspeur = MSSettingsModel()
    @State private var inviteMail: GBMailState?
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                SettingsProfileSection()

                marktspeurSection
                gebruikersSection
                appSection

                Section {
                    Button("Uitloggen", role: .destructive) { confirmLogout = true }
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("settings-logout")
                } footer: {
                    if let user = auth.user {
                        Text("Ingelogd via \(AppConfig.ssoName) als \(user.username).")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Instellingen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Sluiten", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationDestination(for: SettingsRoute.self) { route in
                destination(route)
            }
            .confirmationDialog("Uitloggen?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Uitloggen", role: .destructive) {
                    Task {
                        dismiss()
                        await auth.signOut()
                    }
                }
            } message: {
                Text("Je moet daarna opnieuw inloggen met \(AppConfig.ssoName).")
            }
        }
        .task { await marktspeur.load(api) }
        .task { await loadInviteMail() }
        .onAppear {
            if let initialRoute, path.isEmpty { path = [initialRoute] }
        }
    }

    // MARK: Secties

    private var marktspeurSection: some View {
        Section {
            let st = marktspeur.settings
            row(.claudeAccount, "Claude-account", symbol: "sparkles", color: .orange) {
                if let st {
                    StatusBadge(st.loggedIn ? "Verbonden" : "Niet ingelogd", kind: st.loggedIn ? .ok : .warn)
                }
            }
            row(.marktspeurSearch, "Zoeken", symbol: "magnifyingglass", color: .blue) {
                if let st, !st.zipCode.isEmpty { Text(st.zipCode) }
            }
            row(.marktspeurMail, "E-mail", symbol: "envelope.fill", color: .cyan) {
                if let st { Text(st.mailConfigured ? "Ingesteld" : "Uit") }
            }
            row(.marktspeurNotify, "Meldingen", symbol: "bell.badge.fill", color: .red) {
                if let st { Text(st.webhookURL.isEmpty ? "Uit" : "Webhook") }
            }
        } header: {
            Text("Marktspeur")
        }
    }

    private var gebruikersSection: some View {
        Section {
            row(.inviteMail, "Uitnodigingsmail", symbol: "envelope.open.fill", color: .green) {
                if let s = inviteMail?.status {
                    StatusBadge(s.label, kind: s.tone == .ok ? .ok : s.tone == .bad ? .fail : .warn)
                }
            }
        } header: {
            Text("Gebruikers")
        } footer: {
            Text("Mailserver voor uitnodigingen en wachtwoord-resets uit \(AppConfig.ssoName).")
        }
    }

    private var appSection: some View {
        Section {
            Link(destination: AppConfig.webURL) {
                HStack {
                    Label {
                        Text("Open webversie").foregroundStyle(Color.primary)
                    } icon: {
                        IconTile("safari.fill", color: .blue)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(.tertiaryLabel))
                }
            }
            row(.widgets, "Widgets", symbol: "square.grid.2x2.fill", color: .indigo) { EmptyView() }
            LabeledContent {
                Text(Self.version)
            } label: {
                Label {
                    Text("Versie")
                } icon: {
                    IconTile("info", color: .gray)
                }
            }
        } header: {
            Text("App")
        }
    }

    private func row<Trailing: View>(_ route: SettingsRoute, _ title: String, symbol: String, color: Color,
                                     @ViewBuilder trailing: () -> Trailing) -> some View {
        NavigationLink(value: route) {
            LabeledContent {
                trailing()
            } label: {
                Label {
                    Text(title)
                } icon: {
                    IconTile(symbol, color: color)
                }
            }
        }
        .accessibilityIdentifier("settings-\(route.id)")
    }

    @ViewBuilder
    private func destination(_ route: SettingsRoute) -> some View {
        switch route {
        case .claudeAccount: MSClaudeSettingsView(model: marktspeur)
        case .marktspeurSearch: MSSearchSettingsView(model: marktspeur)
        case .marktspeurMail: MSMailSettingsView(model: marktspeur)
        case .marktspeurNotify: MSNotifySettingsView(model: marktspeur)
        case .inviteMail: GBMailSettingsView(initial: inviteMail) { inviteMail = $0 }
        case .widgets: SettingsWidgetsView()
        }
    }

    private func loadInviteMail() async {
        if let m: GBMailState = try? await api.get("/api/users-mail") { inviteMail = m }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (build \(b))"
    }
}

extension SettingsRoute {
    /// Voor accessibility-identifiers (`settings-<id>`, gebruikt door de screenshot-rondgang).
    var id: String {
        switch self {
        case .claudeAccount: "claude"
        case .marktspeurSearch: "search"
        case .marktspeurMail: "mail"
        case .marktspeurNotify: "notify"
        case .inviteMail: "invitemail"
        case .widgets: "widgets"
        }
    }
}

/// Uitleg: widgets toevoegen aan het beginscherm, het vergrendelscherm en CarPlay.
struct SettingsWidgetsView: View {
    var body: some View {
        List {
            Section {
                widget("Servers", symbol: "server.rack", color: .green,
                       text: "Status van alle servers, laatste en volgende update, volste schijven. Klein, middel, groot en op het vergrendelscherm.")
                widget("Marktspeur", symbol: "tag.fill", color: .orange,
                       text: "De beste vondsten van een zoekopdracht. Houd de widget ingedrukt → Wijzig widget om de zoekopdracht te kiezen.")
                widget("Actual", symbol: "eurosign.circle.fill", color: .purple,
                       text: "De laatste bankimport en hoeveel transacties Claude heeft ingedeeld.")
            } header: {
                Text("Beschikbaar")
            }

            Section {
                step(1, "Houd een lege plek op het beginscherm ingedrukt tot de apps gaan wiebelen.")
                step(2, "Tik linksboven op **Wijzig** → **Voeg widget toe**.")
                step(3, "Zoek **Homelab**, kies een widget en een formaat en tik op **Voeg widget toe**.")
            } header: {
                Text("Beginscherm")
            }

            Section {
                step(1, "Houd het vergrendelscherm ingedrukt en tik op **Pas aan** → **Toegangsscherm**.")
                step(2, "Tik op het vak onder de klok en kies een Homelab-widget.")
            } header: {
                Text("Vergrendelscherm")
            } footer: {
                Text("Widgets gebruiken dezelfde login als de app en verversen zichzelf ongeveer elk half uur. Open de app om ze meteen bij te werken.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Widgets")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func widget(_ title: String, symbol: String, color: Color, text: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(text).font(.footnote).foregroundStyle(.secondary)
            }
        } icon: {
            IconTile(symbol, color: color)
        }
        .padding(.vertical, 2)
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: Circle())
            Text(text).font(.subheadline)
        }
    }
}
