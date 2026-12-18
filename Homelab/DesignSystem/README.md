# DesignSystem

Kleine, herbruikbare bouwstenen. Gebruik deze in plaats van eigen varianten, zodat alle tabs hetzelfde aanvoelen. Alle UI-tekst is Nederlands.

| Bestand | Wat | Voorbeeld |
|---|---|---|
| `StatusBadge.swift` | `StatusKind` (`.ok/.warn/.fail/.info/.neutral` → kleur + `systemImage`), `StatusBadge` (gekleurde pil), `StatusDot` (bolletje) | `StatusBadge("Bijgewerkt", kind: .ok, systemImage: StatusKind.ok.systemImage)` |
| `StateViews.swift` | `EmptyStateView` (ContentUnavailableView + optionele knop), `LoadingView` (spinner + tekst), `ErrorBanner` (rode balk + "Opnieuw") | `ErrorBanner(error) { await load() }` |
| `Loadable.swift` | `Loadable<Value>` (`.idle/.loading/.loaded/.failed(error, stale:)`) + `LoadableView` | zie hieronder |
| `Formatting.swift` | `Date.relativeDutch()` ("5 min geleden", "gisteren"), `Date.shortDutch()`, `Date.fullDutch()`, `.formattedBytes` (Int/Int64/Double), `Formatters.euro/percent/bytes` | `upload.date.relativeDutch()` |
| `Haptics.swift` | `Haptics.tap/selection/success/warning/error()` | `Haptics.success()` na opslaan |
| `AvatarView.swift` | `PersonAvatar` (profielfoto of initialen in een vaste kleur per gebruikersnaam: gebruik deze voor mensen), `AvatarView` (kaal rondje met initialen) | `PersonAvatar(name: u.name, username: u.username, avatarURL: u.avatarURL, size: 40)` |
| `IconTile.swift` | Afgerond vierkant icoon (wit symbool op kleur) voor navigatierijen, zoals Instellingen | `Label { Text("Zoeken") } icon: { IconTile("magnifyingglass", color: .blue) }` |
| `MetricTile.swift` | `MetricTile` (grote waarde + label; `labelLines: 1` voor korte labels in 3 kolommen), `MetricGrid` (vaste kolommen, gelijke hoogte per rij), `.metricGridRow()` (rij zonder kaart/insets), `DS` (gedeelde maten: `tileRadius` 18, `tileSpacing` 12) | `Section { MetricGrid([MetricTile("76%", label: "schijf", tint: .green), …]) }.metricGridRow()` |
| `ActionButton.swift` | `ActionButton` (glas/glasProminent, valt terug op icoon-boven-titel i.p.v. woordafbreking) + `ActionButtonRow` (even breed, in `GlassEffectContainer`) | `ActionButtonRow { ActionButton("Bijwerken", systemImage: "arrow.down.circle", prominent: true) { … }; ActionButton("Schijfcontrole", systemImage: "internaldrive") { … } }` |
| `SheetToolbar.swift` | `.sheetToolbar(cancel:confirm:confirmDisabled:)`: ✕ links, ✓ rechts (vaste conventie voor sheets); `.confirmToolbar(_:disabled:busy:action:)`: alleen ✓ (doorgeschoven pagina, bijv. in Instellingen) | `.sheetToolbar(cancel: { dismiss() }, confirm: save)` |

Accountknop: `.accountToolbar()` staat in `Core/Account/` (op de rootview van elke tab) en opent Instellingen (`Features/Settings/`). Geen eigen instellingen-/tandwielknoppen per tab: zet instellingen als subpagina in Instellingen (zie ARCHITECTURE.md).

## Laadpatroon (`.task` + `.refreshable`)

```swift
@Environment(APIClient.self) private var api
@State private var state: Loadable<[Search]> = .idle

func load() async {
    state.beginLoading()                 // spinner alleen als er nog geen data is
    do { state = .loaded(try await api.get("/api/searches")) }
    catch { state.fail(error) }          // houdt oude data vast; negeert annuleren
}

var body: some View {
    NavigationStack {
        LoadableView(state, retry: load) { searches in
            List(searches) { … }
        }
        .navigationTitle("Marktspeur")
        .accountToolbar()
        .task { await load() }
        .refreshable { await load() }
    }
}
```

## Liquid Glass
- Native `TabView`, toolbars, `.searchable` en sheets krijgen automatisch glas; zet géén eigen achtergronden op toolbars.
- Glas alleen voor bediening (knoppen, zwevende acties), nooit voor inhoud (lijsten, kaarten).
- Knoppen: `.buttonStyle(.glass)` of `.glassProminent` (hoofdactie). Meerdere glazen elementen naast elkaar in een `GlassEffectContainer`.

## Layoutregels (Apple HIG, gecontroleerd met screenshots, zie "Visual QA" in ARCHITECTURE.md)
- **Lijsten**: `.insetGrouped`; laat de lijst de marges doen (16 pt kaartrand, 20 pt tekstinzet). Geen eigen `.padding(.horizontal)` op rij-inhoud en geen kaart (achtergrond + hoekradius) ín een lijstrij: dat geeft dubbele achtergronden en scheve randen.
- **Eigen kaarten/tegels** (hero, tegels, knoppenrij): in een eigen `Section` met `.metricGridRow()` (insets 0, achtergrond clear). Dan lijnen hun randen exact uit met de lijstkaarten erboven/eronder. Hoekradius `DS.tileRadius`, altijd `style: .continuous`.
- **Tekst die bij een lijstrij hoort maar buiten een kaart staat** (ondertitel onder de navigatietitel): als `Section { } header: { Text(...) }` of `footer:`, niet als losse rij met insets 0 (dan valt hij tegen de schermrand).
- **Sectiekoppen**: gewoon `Section("Titel")`; iOS 26 bepaalt stijl en uitlijning. Geen eigen `.textCase(.uppercase)`/fonts.
- **Lettertypen**: alleen tekststijlen (`.body`, `.subheadline`, `.footnote`, `.caption`, `.title3` …), geen `size:`. Teksten in knoppen/tegels: `lineLimit(1)` + `minimumScaleFactor(0.8)`; nooit woorden laten afbreken ("Schijfcont-role"): gebruik `ActionButton`.
- **Knoppen**: hoofdactie `.glassProminent`, overige `.glass`; in één rij altijd dezelfde `controlSize` en hoogte (`ActionButtonRow`). Sheets: ✕/✓ via `.sheetToolbar`; zet daarnaast géén tweede bevestigknop onderin (kies één van de twee).
- **Icoontegels in rijen**: 30-36 pt, `RoundedRectangle(cornerRadius: DS.iconTileRadius, style: .continuous)`, symbool `.font(.body.weight(.semibold))`, zoals Instellingen.
- **Afbeeldingen**: vaste beeldverhouding (`.aspectRatio(4/3, contentMode: .fill)` + `.frame` + `.clipShape(.rect(cornerRadius:, style: .continuous))`), nooit uitrekken.
- **Toolbar**: de avatar (`.accountToolbar()`) staat in een gewone glazen toolbarknop (zelfde hoogte als de andere knoppen), in een eigen bubbel (ToolbarSpacer). SwiftUI zet items van de buitenste modifier eerst: staat `.accountToolbar()` ná je `.toolbar`, dan komt de avatar links van je eigen trailing-knop (zie `04-marktspeur-top`). Wil je hem helemaal rechts, zet `.accountToolbar()` dan vóór je eigen `.toolbar { }` (en controleer met screenshots).

### Valkuilen (uit de polish-ronde, 2026-12-17)
- `.metricGridRow()` hoort op de **rij-inhoud**, niet op de `Section`: op de Section haalt hij ook de inset van header/footer weg (afgeknipte ondertitels).
- `ActionButton` zet zijn tekstkleur expliciet (in een List-rij werd hij anders onzichtbaar).
- `.sheetToolbar(..., confirmTitle:)`: geef de ✓ de echte actienaam ("Uploaden", "Bijwerken") voor VoiceOver.
- Tegels in één rij moeten dezelfde inhoud-opbouw hebben: één label dat afbreekt maakt die tegel hoger en de rest lijkt dan leeg onderin. Korte labels + `labelLines: 1`.
- Een eigen afbeelding (profielfoto) in een toolbarknop: `.renderingMode(.original)`, anders kan iOS hem als sjabloon (eenkleurig) tekenen.
- De zwevende tabbalk: `.accountToolbar()` geeft de rootview van elke tab 12 pt extra onderruimte (`safeAreaPadding`), anders plakt de laatste voetnoot tegen de tabbalk. Geen eigen onderpadding meer toevoegen.
