import SwiftUI
import UIKit

/// `AvatarView` met initialen uit de naam en een kleur afgeleid van de gebruikersnaam (zelfde hash als de webversie).
struct GBAvatar: View {
    let name: String
    let username: String
    var size: CGFloat = 36

    private static let hexColors: [UInt32] = [0xff9500, 0x34c759, 0x007aff, 0xaf52de, 0xff2d55, 0x5ac8fa, 0xffcc00, 0x5856d6, 0x30b0c7, 0xa2845e]

    private static func color(hex: UInt32) -> Color {
        let r = Double((hex >> 16) & 0xff) / 255
        let g = Double((hex >> 8) & 0xff) / 255
        let b = Double(hex & 0xff) / 255
        return Color(red: r, green: g, blue: b)
    }

    private var initials: String {
        let parts = (name.isEmpty ? username : name)
            .split(whereSeparator: { $0 == " " || $0 == "-" || $0.isNewline }).map(String.init)
        let first = parts.first?.first.map(String.init) ?? "?"
        let last = parts.count > 1 ? (parts.last?.first.map(String.init) ?? "") : ""
        return (first + last).uppercased()
    }

    private var color: Color {
        var h: UInt32 = 0
        for c in username.utf16 { h = h &* 31 &+ UInt32(c) }
        return Self.color(hex: Self.hexColors[Int(h % UInt32(Self.hexColors.count))])
    }

    var body: some View {
        AvatarView(initials: initials, size: size, tint: color)
    }
}

/// App-icoon: zelfde iconen als de Apps-tab (live catalogus, gekoppeld op URL of naam), anders de eerste letter.
struct GBAppIcon: View {
    let slug: String
    let name: String
    var url: String? = nil
    var size: CGFloat = 32

    /// Deze app zelf (zelfde host als de backend) → eigen logo.
    private var isSelf: Bool {
        if slug == "homelab" { return true }
        guard let host = url.flatMap({ URL(string: $0)?.host }) else { return false }
        return host == AppConfig.baseURL.host
    }

    var body: some View {
        Group {
            if isSelf {
                Image("Logo").resizable().scaledToFit()
            } else {
                RemoteAppIcon(entry: AppCatalogStore.shared.entry(url: url, name: name, slug: slug),
                              fallbackLetter: String(name.first ?? "?"))
            }
        }
        .padding(size * 0.14)
        .frame(width: size, height: size)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: DS.iconTileRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Groot rond icoon met titel en uitleg (resultaatschermen).
struct GBHero: View {
    let systemImage: String
    let tint: Color
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.title2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 60, height: 60)
                .background(tint.gradient, in: Circle())
                .shadow(color: tint.opacity(0.4), radius: 10, y: 5)
            Text(title).font(.title3.weight(.bold))
            Text(text).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }
}

/// Korte melding onderaan (zoals de toast in de webversie).
struct GBToastModifier: ViewModifier {
    let store: GBStore

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let msg = store.toast {
                Text(msg)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { withAnimation { store.toast = nil } }
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.spring(duration: 0.35), value: store.toast)
    }
}

/// Schakelaars per app, in drie groepen (eigen account / deelt jouw gegevens / beheertools ingeklapt).
/// Wordt gebruikt in het detail (direct opslaan) en in het toevoegformulier.
struct GBAccessSections: View {
    let options: [GBAccessOption]
    let selected: Set<String>
    var disabled: Bool = false
    let onToggle: (GBAccessOption, Bool) -> Void
    /// Extra rij onder een optie (bijv. een gebruikersnaam die de app nodig heeft, `needs`).
    var extra: ((GBAccessOption) -> AnyView?)? = nil
    var header: String? = nil
    /// Uitleg onder de laatste groep (bijv. "Wijzigingen gelden meteen").
    var footer: String? = nil

    @State private var adminExpanded: Bool?

    private var lastCategory: GBCategory? {
        GBCategory.allCases.last { cat in options.contains { $0.cat == cat.rawValue } }
    }

    var body: some View {
        ForEach(GBCategory.allCases) { cat in
            let list = options.filter { $0.cat == cat.rawValue }
            let isLast = cat == lastCategory
            if !list.isEmpty {
                let on = list.filter { selected.contains($0.key) }.count
                if cat == .admin {
                    Section {
                        DisclosureGroup(isExpanded: Binding(get: { adminExpanded ?? (on > 0) },
                                                            set: { adminExpanded = $0 })) {
                            Label {
                                Text(cat.note ?? "").font(.footnote)
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            }
                            .listRowBackground(Color.orange.opacity(0.12))
                            rows(list)
                        } label: {
                            HStack {
                                Text(cat.title)
                                Spacer()
                                if on > 0 { StatusBadge("\(on) aan", kind: .warn) }
                            }
                        }
                    } footer: {
                        if isLast, let footer { Text(footer) }
                    }
                } else {
                    Section {
                        rows(list)
                    } header: {
                        // Eén kopniveau: de eerste groep krijgt de sectietitel ("Toegang"), de uitleg
                        // dat het om een eigen account gaat staat in de footer.
                        if cat == .own, let header {
                            Text(header)
                        } else {
                            Text(cat.title)
                        }
                    } footer: {
                        VStack(alignment: .leading, spacing: 6) {
                            if cat == .own, header != nil {
                                Text("Hier krijgt diegene een eigen account.")
                            } else if let n = cat.note {
                                Text(n)
                            }
                            if isLast, let footer { Text(footer) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func rows(_ list: [GBAccessOption]) -> some View {
        ForEach(list) { x in
            Toggle(isOn: Binding(get: { selected.contains(x.key) }, set: { onToggle(x, $0) })) {
                HStack(spacing: 12) {
                    GBAppIcon(slug: x.slug, name: x.label)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(x.label)
                        if !x.sub.isEmpty {
                            Text(x.sub).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .disabled(disabled)
            if selected.contains(x.key), let row = extra?(x) {
                row
            }
        }
    }
}
