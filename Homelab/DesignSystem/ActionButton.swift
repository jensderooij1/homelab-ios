import SwiftUI

/// Actieknop voor een rij knoppen bovenaan een scherm (glas; de hoofdactie `.glassProminent`).
/// Twee opbouwen, per rij gekozen via `ActionButtonRow(stacked:)` zodat alle knoppen even hoog zijn:
/// - naast elkaar (standaard): icoon + titel op één regel, capsule (2 knoppen);
/// - `stacked`: icoon boven een kleine titel, afgeronde tegel (3-4 knoppen, zoals op een contactkaart).
/// Teksten breken nooit midden in een woord af (`lineLimit(1)` + `minimumScaleFactor`).
struct ActionButton: View {
    let title: String
    let systemImage: String
    var prominent = false
    var role: ButtonRole?
    let action: () -> Void
    @Environment(\.actionButtonStacked) private var stacked
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, systemImage: String, prominent: Bool = false, role: ButtonRole? = nil,
         action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.prominent = prominent
        self.role = role
        self.action = action
    }

    private var foreground: AnyShapeStyle {
        // Expliciet: in een List krijgt de inhoud anders de accent-tint en verdwijnt hij tegen de
        // (accent-gekleurde) glassProminent-achtergrond.
        if prominent { return AnyShapeStyle(.white) }
        return role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary)
    }

    @ViewBuilder private var label: some View {
        if stacked {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.medium))
                    .frame(height: 24)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.vertical, 6)
        } else {
            Label(title, systemImage: systemImage)
                .labelStyle(.titleAndIcon)
                .font(.body.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(minHeight: 24)
        }
    }

    var body: some View {
        let button = Button(role: role, action: action) {
            label
                .foregroundStyle(foreground)
                .opacity(isEnabled ? 1 : 0.45)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .controlSize(.large)
        .buttonBorderShape(stacked ? ButtonBorderShape.roundedRectangle(radius: DS.tileRadius) : .capsule)
        .accessibilityLabel(title)
        if prominent {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.glass)
        }
    }
}

/// Rij van 2-4 `ActionButton`s, even breed en even hoog.
///
/// **In een `List`: zet de rij in de header van een (lege) `Section`, niet in een lijstrij** —
/// gebruik `ActionButtonSection` of `.actionRowHeader()`. In een kaartloze lijstrij
/// (`.metricGridRow()`) tekent iOS 26 in light mode een grijze band (zo groot als de rij) achter
/// glazen knoppen; in een header niet (onderzocht met `ButtonBandLab`, 2026-12-17).
/// In een gewone (witte) kaartrij is de rij wel in orde.
struct ActionButtonRow<Content: View>: View {
    var stacked = false
    @ViewBuilder var content: Content

    init(stacked: Bool = false, @ViewBuilder content: () -> Content) {
        self.stacked = stacked
        self.content = content()
    }

    var body: some View {
        GlassEffectContainer(spacing: 0) {
            HStack(spacing: stacked ? DS.tileSpacing : 10) { content }
        }
        .environment(\.actionButtonStacked, stacked)
    }
}

/// Sectie met alleen een knoppenrij (als header, zie `ActionButtonRow`) en optioneel een footer.
struct ActionButtonSection<Buttons: View, Footer: View>: View {
    var stacked = false
    @ViewBuilder var buttons: Buttons
    @ViewBuilder var footer: Footer

    init(stacked: Bool = false, @ViewBuilder buttons: () -> Buttons,
         @ViewBuilder footer: () -> Footer) {
        self.stacked = stacked
        self.buttons = buttons()
        self.footer = footer()
    }

    var body: some View {
        Section {
        } header: {
            ActionButtonRow(stacked: stacked) { buttons }
                .actionRowHeader()
        } footer: {
            footer
        }
    }
}

extension View {
    /// Voor inhoud (knoppenrij, evt. met ondertitel/kiezer) in een `Section`-header: randen gelijk
    /// aan de lijstkaarten (insets 0), geen hoofdletters/kopstijl.
    func actionRowHeader() -> some View {
        self
            .textCase(nil)
            .font(.body)
            .foregroundStyle(.primary)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
    }
}

extension ActionButtonSection where Footer == EmptyView {
    init(stacked: Bool = false, @ViewBuilder buttons: () -> Buttons) {
        self.init(stacked: stacked, buttons: buttons) { EmptyView() }
    }
}

private struct ActionButtonStackedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var actionButtonStacked: Bool {
        get { self[ActionButtonStackedKey.self] }
        set { self[ActionButtonStackedKey.self] = newValue }
    }
}

#Preview {
    List {
        ActionButtonSection(stacked: true) {
            ActionButton("Nu bijwerken", systemImage: "arrow.down.circle", prominent: true) {}
            ActionButton("Schijfcontrole", systemImage: "internaldrive") {}
            ActionButton("Proefdraai", systemImage: "checklist") {}
        }
        ActionButtonSection {
            ActionButton("Nu zoeken", systemImage: "play.fill", prominent: true) {}
            ActionButton("Bewerken", systemImage: "pencil") {}
        }
        Section("Kaart") { Text("Rij") }
    }
}
