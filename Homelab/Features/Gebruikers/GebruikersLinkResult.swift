import SwiftUI
import UIKit

/// Resultaat van een uitnodiging/reset: mailstatus + de link zelf (kopiëren of delen).
struct GBLinkResultContent: View {
    let presentation: GBLinkPresentation
    var goToUser: () -> Void
    @State private var copied = false

    private var r: GBLinkResult { presentation.result }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if let error = r.error {
                    GBHero(systemImage: "exclamationmark", tint: .orange, title: "Account gemaakt, link niet", text: error)
                } else {
                    hero
                    if let link = r.link {
                        linkBox(link)
                        buttons(link)
                    }
                    Text((presentation.kind == "invite" ? "Hiermee stelt diegene een wachtwoord in" : "Hiermee kiest diegene een nieuw wachtwoord")
                         + " en is daarna meteen ingelogd. Eén keer te gebruiken, geldig tot \(r.expires?.gbDay ?? "—").")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button {
                    goToUser()
                } label: {
                    Label("Naar \(presentation.name)", systemImage: "person.crop.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
    }

    @ViewBuilder private var hero: some View {
        let name = presentation.name
        switch r.mail {
        case "sent":
            GBHero(systemImage: "checkmark", tint: .green, title: "Mail verstuurd",
                   text: "\(name) krijgt een mail op \(r.email ?? "het e-mailadres"). Wil je zeker zijn, stuur de link dan ook zelf.")
        case "unconfirmed":
            GBHero(systemImage: "exclamationmark", tint: .orange, title: "Mail niet bevestigd",
                   text: "\(AppConfig.ssoName) heeft de mail waarschijnlijk niet kunnen versturen (meestal is het app-wachtwoord van de mailserver verlopen). Stuur deze link zelf naar \(name).")
        default:
            GBHero(systemImage: "link", tint: .blue, title: "Link klaar",
                   text: "Stuur deze link zelf naar \(name), bijvoorbeeld via WhatsApp of iMessage.")
        }
    }

    private func linkBox(_ link: String) -> some View {
        Text(link)
            .font(.footnote.monospaced())
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: DS.tileRadius, style: .continuous))
    }

    private func buttons(_ link: String) -> some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = link
                    Haptics.success()
                    withAnimation { copied = true }
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        withAnimation { copied = false }
                    }
                } label: {
                    Label(copied ? "Gekopieerd" : "Kopieer", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)

                if let url = URL(string: link) {
                    ShareLink(item: url, subject: Text("Homelab-login"), message: Text(shareText)) {
                        Label("Deel…", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
            }
            .controlSize(.large)
        }
    }

    private var shareText: String {
        let app = presentation.appName.map { " voor " + $0 } ?? ""
        return presentation.kind == "invite"
            ? "Hoi \(presentation.name)! Met deze link maak je je wachtwoord aan\(app):"
            : "Hoi \(presentation.name), met deze link kies je een nieuw wachtwoord:"
    }
}

/// Als losse sheet (na "Uitnodiging mailen"/"Alleen link" in lijst of detail).
struct GBLinkResultSheet: View {
    let presentation: GBLinkPresentation
    @Environment(GBStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GBLinkResultContent(presentation: presentation) {
                dismiss()
                if store.path.last != presentation.pk { store.path = [presentation.pk] }
            }
            .navigationTitle(presentation.title)
            .navigationBarTitleDisplayMode(.inline)
            .sheetToolbar(cancel: { dismiss() })
        }
        .presentationDetents([.large])
    }
}
