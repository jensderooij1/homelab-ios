# Homelab iOS: architectuur en contract

Native SwiftUI-client voor een zelf gehost dashboard (backend: FastAPI, niet in deze repo). iOS 26+, Liquid Glass, Nederlandse UI.

Alle omgevingsspecifieke instellingen (backend-URL, OIDC-client, URL-scheme, bundle-id) zitten in `Config/Private.xcconfig`: niet in git, CI schrijft hem uit het secret `HOMELAB_CONFIG`. Zie `Config/Private.example.xcconfig` en `Core/Config/AppConfig.swift`.

## Mappen

```
project.yml                  XcodeGen-project (geen .xcodeproj in git)
Config/Info.plist            wordt door XcodeGen gegenereerd uit project.yml (properties daar aanpassen)
Config/Private.xcconfig      buildconfiguratie (gitignored; voorbeeld: Private.example.xcconfig)
Fixtures/                    demo-fixtures.tar.gz.enc (versleutelde demo-fixtures, zie scripts/fixtures.sh)
.github/workflows/build.yml  CI: bouwt ongetekende Homelab.ipa (versleuteld artifact)
scripts/                     crypt.sh, fixtures.sh, fetch-ipa.sh, shots.sh (Visual QA), ci-*.sh (alleen CI)
HomelabUITests/              ScreenshotTests: loopt alle schermen langs in demomodus → screenshots
HomelabWidgets/              widget-extensie (WidgetBundle, providers, Marktspeur-AppIntent, WidgetFetcher/WidgetLoader)
Config/*.entitlements        App Group-sjablonen, door scripts/ci-sign.sh ad-hoc ingebed (zie "Widgets")
Homelab/
  App/                       HomelabApp (entry), RootView + MainTabView, LoginView
  Core/
    Config/                  AppConfig (leest de buildconfiguratie uit Info.plist)
    Auth/                    AuthManager, OAuthConfig, Keychain, PKCE
    Networking/              APIClient, APIError, HTTPMethod, EmptyResponse/NoBody, JSONValue, DateParsing, RemoteCache
    Routing/                 AppRouter, AppTab
    Demo/                    DemoMode + DemoServer (launch-arg -HomelabDemo → fixtures i.p.v. netwerk)
    Account/                 .accountToolbar(), MyAvatar, ProfileStore (+ AvatarImages: profielfoto's met cache)
  Shared/                    in app én widget: SharedEnvironment, TokenStore, WidgetSnapshot, WidgetDataBuilder,
                             WidgetSupport (links, opmaak, foto's), Views/ (widgetviews)
  Core/Widgets/              WidgetBridge (app schrijft momentopnames), WidgetLab (DEBUG)
  DesignSystem/              StatusBadge, EmptyStateView, LoadingView, ErrorBanner, Loadable, Formatting, Haptics, SheetToolbar (zie README.md daar)
  Features/
    Settings/                SettingsView (app-brede Instellingen), SettingsProfile (foto kiezen/maken), Widgets-uitleg
    Apps/                    AppsView, AppCatalog (live catalogus + iconen met cache op het toestel)
    Servers/ServersView.swift        placeholder
    Actual/ActualView.swift          placeholder (toont pendingUpload)
    Marktspeur/MarktspeurView.swift  placeholder
    Gebruikers/GebruikersView.swift  placeholder
  Resources/DemoFixtures/    (gitignored) demo_*.json + demo_icon_*.png na `scripts/fixtures.sh decrypt` (alleen Debug)
  Resources/Assets.xcassets  AppIcon, Logo
```

## Regels voor feature-agents
1. **Raak alleen `Homelab/Features/<JouwTab>/` aan.** Alles wat gedeeld is staat in `Core/` en `DesignSystem/`; heb je daar iets nieuws nodig, meld het (niet zelf aanpassen).
2. De rootview van je tab heet zoals de placeholder (`ServersView`, `ActualView`, `MarktspeurView`, `GebruikersView`), heeft geen parameters, en bevat zelf een `NavigationStack` met `.navigationTitle(...)` en `.accountToolbar()`.
3. Nieuwe bestanden: gewoon aanmaken onder je map. `project.yml` gebruikt een mapbron (`sources: - path: Homelab`), dus elk `.swift`/resourcebestand wordt automatisch meegenomen; `*.md` is uitgesloten. Geen projectwijzigingen nodig.
4. Prefix bestandsbrede (internal) typenamen met je feature als ze generiek zijn (`ServerHost`, `ActualUpload`, niet `Item`), anders botsen ze met andere tabs (één module).
5. Nederlands in alle UI-tekst. Sheets: ✕ links, ✓ rechts (`.sheetToolbar`). Native lijsten (`.insetGrouped`), SF Symbols, Dynamic Type, donkere modus.
6. Geen derde-partij-packages. De enige extensie is `HomelabWidgets` (zie "Widgets"); geen andere entitlements dan de App Group.

## AuthManager (`Core/Auth/AuthManager.swift`)

`@Observable @MainActor final class AuthManager` — in views: `@Environment(AuthManager.self) private var auth`.

```swift
static let shared: AuthManager
enum State { case signedOut, signedIn }
private(set) var state: State
private(set) var user: AuthUser?           // username, name?, email?, displayName, initials
private(set) var isSigningIn: Bool
var errorMessage: String?

func signIn() async                        // ASWebAuthenticationSession (gedeelde Safari-sessie → passkeys), PKCE S256
func validAccessToken() async throws -> String               // ververst als < 60 s geldig
func refreshAccessToken(staleToken: String? = nil) async throws -> String  // single-flight
func signOut() async                       // revoke + Keychain wissen
func signOutLocally(message: String?)      // zonder netwerk, toont loginscherm met melding
```
OAuth: publieke client (`HOMELAB_OAUTH_CLIENT_ID`), scopes `openid profile email offline_access`, redirect `<HOMELAB_URL_SCHEME>://oauth`, endpoints in `OAuthConfig` (onder `HOMELAB_AUTH_BASE`). Tokens (access/refresh/id + vervaltijd) staan als JSON in de Keychain (`kSecAttrAccessibleAfterFirstUnlock`), via `TokenStore` (`Shared/`), dat de app en de widget delen: verversen gebeurt onder een bestandsslot en leest vlak ervoor de nieuwste tokens uit de Keychain (zie "Widgets"). Refresh-token geweigerd (400/401) → automatisch uitgelogd. Netwerkfout bij verversen → `APIError.network`, blijft ingelogd. Feature-code hoeft AuthManager normaal niet aan te raken: `APIClient` regelt tokens.

## APIClient (`Core/Networking/APIClient.swift`)

`@Observable @MainActor final class APIClient` — in views: `@Environment(APIClient.self) private var api`. Base `AppConfig.baseURL` (`HOMELAB_BASE_URL`).

```swift
func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], decoder: JSONDecoder = JSONDecoder()) async throws -> T
func getJSON(_ path: String, query: [URLQueryItem] = []) async throws -> JSONValue
func send<T: Decodable, B: Encodable>(_ method: HTTPMethod, _ path: String, body: B?, query: [URLQueryItem] = [],
                                      encoder: JSONEncoder = JSONEncoder(), decoder: JSONDecoder = JSONDecoder()) async throws -> T
func send<T: Decodable>(_ method: HTTPMethod, _ path: String, query: [URLQueryItem] = [], decoder: JSONDecoder = JSONDecoder()) async throws -> T
func perform<B: Encodable>(_ method: HTTPMethod, _ path: String, body: B?, query: [URLQueryItem] = [], encoder: JSONEncoder = JSONEncoder()) async throws
func perform(_ method: HTTPMethod, _ path: String, query: [URLQueryItem] = []) async throws
func upload<T: Decodable>(_ path: String, data: Data, filename: String, mimeType: String, fieldName: String = "file",
                          extraFields: [String: String] = [:], decoder: JSONDecoder = JSONDecoder()) async throws -> T
func fetch(_ method: HTTPMethod, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
           contentType: String? = nil, headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse)  // gooit bij niet-2xx
func raw(_ method: HTTPMethod = .get, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
         contentType: String? = nil, headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse)    // elke status terug
enum HTTPMethod { case get, post, put, patch, delete }
struct EmptyResponse: Codable   // als T voor lege antwoorden
struct NoBody: Encodable
```

Gedrag:
- Elke request: `Authorization: Bearer`, `X-Requested-With: homelab` (CSRF-eis van de backend voor POST/PUT/PATCH/DELETE), `Accept: application/json`.
- Redirects worden niet gevolgd. 401 of 3xx naar de SSO-host (of een forward-auth-outpost) = token ongeldig → één refresh + retry; nog steeds geweigerd → uitloggen, `APIError.notAuthenticated`.
- `path` mag een query bevatten (`"/api/x?y=1"`); `query:` wordt toegevoegd.
- Geannuleerde requests gooien `CancellationError` (negeren; `Loadable.fail` doet dat al).

Voorbeelden:
```swift
struct Search: Decodable, Identifiable {
    let id: Int; let name: String; let lastRun: Date?
    enum CodingKeys: String, CodingKey { case id, name, lastRun = "last_run" }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id); name = try c.decode(String.self, forKey: .name)
        lastRun = try c.decodeDateIfPresent(forKey: .lastRun)
    }
}
let searches: [Search] = try await api.get("/api/searches")
let created: JSONValue = try await api.send(.post, "/api/searches", body: ["name": "fiets"])
try await api.perform(.delete, "/api/searches/3")
// LET OP: /api/fleet/* gaat via de backend naar de fleet-API. Die wil voor POST `X-Requested-With: <AppConfig.fleetCSRF>`
// en /api/fleet/upload neemt de RUWE body (octet-stream + X-Filename/X-Bank), géén multipart. Zie Features/Actual.
let (_, _) = try await api.fetch(.post, "/api/fleet/run/check", headers: ["X-Requested-With": AppConfig.fleetCSRF])
let v = try await api.getJSON("/api/fleet/status"); let n = v["hosts"]?.array?.count
// snake_case in één keer: let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase; try await api.get(path, decoder: d)
```

### APIError
`.notAuthenticated`, `.network(URLError)`, `.http(status: Int, detail: String?)`, `.decoding(String)`, `.invalidURL(String)`. `localizedDescription` is Nederlands; bij `.http` is het de FastAPI-`detail` (of `error`/platte tekst) als die er is. `error.statusCode` geeft de HTTP-status.

### JSONValue
`enum JSONValue: Codable, Hashable { case null, bool, number(Double), string, array, object }` met `v["key"]`, `v[0]`, `.string/.double/.int/.bool/.array/.object/.isNull/.displayString` en `decode(_:decoder:)`.

### Datums (`DateParsing.swift`)
Geen globale strategie. `DateParsing.parse(String) -> Date?` (ISO 8601 met/zonder fractie/tijdzone, Python-microseconden, sqlite `YYYY-MM-DD HH:MM:SS`, `YYYY-MM-DD`, epoch; zonder tijdzone = UTC), `KeyedDecodingContainer.decodeDate(forKey:)` / `decodeDateIfPresent(forKey:)`, of opt-in `JSONDecoder.lenientDates()`.

## AppRouter (`Core/Routing/AppRouter.swift`)

`@Observable @MainActor final class AppRouter` — `@Environment(AppRouter.self) private var router`.
```swift
enum AppTab: String { case apps, servers, actual, marktspeur, gebruikers }
var selectedTab: AppTab
var pendingUpload: URL?          // .xls/.csv via "Open in Homelab" (kopie in tmp/uploads); Actual zet hem op nil na verwerken
func handleOpenURL(_ url: URL)   // bestanden → pendingUpload + Actual-tab; <scheme>://<tab> → die tab
```
Actual-agent: reageer met `.onChange(of: router.pendingUpload, initial: true)`.

## App shell
- `RootView`: `LoginView` als uitgelogd, anders `MainTabView` (TabView met `Tab(..., value:)`, `.tabBarMinimizeBehavior(.onScrollDown)`). `MainTabView` laadt het profiel (`ProfileStore`) en toont de enige Instellingen-sheet.
- `.accountToolbar()` (Core/Account): avatar (profielfoto of initialen) in een standaard glazen toolbarknop rechtsboven → `router.openSettings()`.

## Instellingen (`Features/Settings/`)
Eén scherm voor de hele app: sheet met `NavigationStack` en een `insetGrouped` lijst. Geen tandwielen of instellingensheets per tab: nieuwe instellingen komen hier als subpagina.

| Sectie | Inhoud | Code |
|---|---|---|
| Profiel | grote avatar, naam, e-mail/gebruikersnaam, "Wijzig foto" (fotobibliotheek of camera met vierkante uitsnede, foto verwijderen) | `SettingsProfile.swift`, `ProfileStore` |
| Marktspeur | Claude-account, Zoeken (postcode, model, denkniveau), E-mail (SMTP + testmail), Meldingen (webhook, adres) | `Features/Marktspeur/MarktspeurSettings.swift` (`MSSettingsModel` + één view per pagina) |
| Gebruikers | Uitnodigingsmail (status, app-wachtwoord testen en bewaren) | `Features/Gebruikers/GebruikersMailSettings.swift` |
| App | Open webversie, Widgets (uitleg toevoegen), versie | `SettingsView.swift` |
| | Uitloggen (met bevestiging) | |

Openen vanuit code: `router.openSettings()` of met een subpagina `router.openSettings(.inviteMail)` (`SettingsRoute` in `AppRouter.swift`, bijv. vanuit een waarschuwing in een tab). Tabs die van een instelling afhangen herladen met `.onChange(of: router.settingsPresented)` zodra de sheet sluit. Subpagina's bewaren met ✓ rechtsboven (`.confirmToolbar`) en gaan dan terug; terug zonder ✓ = niets gewijzigd.

## Profielfoto
- `GET /api/me` → `{"username", "avatar_url"}`; `avatar_url` is een pad met versie (`/api/avatars/<naam>?v=<n>`) of `null`.
- `PUT /api/me/avatar`: ruwe JPEG-body (`Content-Type: image/jpeg`, max 3 MB) → zelfde JSON. `DELETE /api/me/avatar` verwijdert hem.
- `GET /api/avatars/<naam>` → JPEG (404 als er geen is). Lijsten van gebruikers geven per gebruiker ook `avatar_url`.
- Client: `ProfileStore.upload` snijdt het midden vierkant uit en verkleint tot 512×512 JPEG (kwaliteit 0,8). `AvatarImages` cachet in het geheugen en via `RemoteCache` (sleutel = pad incl. versie, dus een nieuwe foto = nieuwe sleutel).
- Eén identiteit: gebruik overal `PersonAvatar(name:username:avatarURL:size:)` (DesignSystem) of `MyAvatar` voor de ingelogde gebruiker. Foto, anders initialen in een kleur uit de gebruikersnaam (zelfde hash als de webversie). Is de persoon de ingelogde gebruiker, dan gebruikt `PersonAvatar` de foto uit `ProfileStore` (direct bijgewerkt na een wijziging).
- Document types in Info.plist: `com.microsoft.excel.xls` en `public.comma-separated-values-text`, rank Alternate, `LSSupportsOpeningDocumentsInPlace = NO`. URL-scheme uit `HOMELAB_URL_SCHEME`.

## CI
`.github/workflows/build.yml` (runner standaard `macos-15`, dat ook Xcode 26 heeft; `macos-26` staat vaak lang in de wachtrij; kies via dispatch-input `runner`; hoogste Xcode 26 via `xcode-select`): `scripts/ci-config.sh` (schrijft `Config/Private.xcconfig` uit het secret `HOMELAB_CONFIG`, faalt duidelijk als een secret of sleutel ontbreekt) → `brew install xcodegen` → `xcodegen generate` → `xcodebuild build -configuration Release` → `scripts/ci-sign.sh` (ad-hoc handtekening met App Group-entitlements, controleert dat `PlugIns/HomelabWidgets.appex` erin zit) → `Payload/Homelab.app` zippen tot `Homelab.ipa` → versleuteld (`scripts/crypt.sh`, secret `DEMO_KEY`) als artifact `Homelab-ipa-enc` (3 dagen). Geen GitHub Releases. Build-nummer = `github.run_number`. Concurrency: per branch, oude run wordt geannuleerd. Lokaal is er geen Swift-compiler: CI is de compiler.

De repo is publiek, dus: logs tonen alleen Swift-diagnostiek en samenvattingen (`scripts/ci-log-summary.sh`); het volledige buildlog gaat bij een fout versleuteld mee (`build-log-enc`). Nooit configuratiewaarden, fixtures of screenshots naar de log schrijven (geen `cat`, geen `set -x`).

Secrets: `HOMELAB_CONFIG` (inhoud van `Config/Private.xcconfig`) en `DEMO_KEY` (sleutel voor fixtures en artifacts).

Swift: taalmodus 5 met `SWIFT_STRICT_CONCURRENCY=minimal` (pragmatisch). Core-types zijn `@MainActor`; roep ze aan vanuit views/`.task`.

Installeren: `scripts/fetch-ipa.sh /tmp/Homelab.ipa` (nieuwste geslaagde build op `main`, ontsleuteld) en daarna met SideStore/AltStore/Sideloadly (die ondertekenen opnieuw).

## Visual QA (screenshots)

Niemand hoeft een Mac te hebben om de UI te zien: de CI-job `screenshots` (zelfde workflow) bouwt Debug, start een iPhone 17 Pro-simulator (statusbalk 9:41) en draait `HomelabUITests/ScreenshotTests`, die elk scherm in licht, donker en (deels) xxxLarge-tekst fotografeert. Draait bij `workflow_dispatch` of bij een push met `[shots]` in de commitboodschap. Kost ~15-20 macOS-minuten: bundel je wijzigingen.

```bash
scripts/shots.sh --trigger   # nieuwe run op de huidige branch starten, wachten, downloaden
scripts/shots.sh --trigger widgets light            # alleen het widget-lab, licht (runner standaard macos-15)
scripts/shots.sh --trigger servers light,dark macos-26
scripts/shots.sh --trigger settings light,dark      # Instellingen + alle subpagina's
scripts/shots.sh             # nieuwste screenshots-run van deze branch downloaden (wacht als hij loopt)
scripts/shots.sh <run-id>    # specifieke run
```
Het artifact `screenshots-enc` is versleuteld; `shots.sh` ontsleutelt het. PNG's komen in `/tmp/shots-<branch>/` (max 1400 px hoog, namen als `02-servers-hostsheet-dark.png`, plus `test.log`) en zijn met de Read-tool te bekijken. Schijf is krap: `rm -rf /tmp/shots-*` als je klaar bent.

**Demomodus** (`Core/Demo/DemoMode.swift`), via launch-argumenten:
- `-HomelabDemo`: ingelogd als demogebruiker; `APIClient.raw` vraagt niets aan het netwerk maar `DemoServer`: `GET pad?query` → `demo_index.json` → fixture (exact met gesorteerde query, dan zonder query, dan met `*` per padsegment). Onbekende GET → 404, POST/PUT/PATCH/DELETE → `{"ok":true}` (een nieuwe profielfoto blijft dus alleen in de cache van de app). Profielfoto's: `/api/avatars/<naam>` → `demo_avatar_<naam>.png`. Afbeeldingen (AsyncImage, Marktplaats-CDN) gaan wél over het echte netwerk.
- `-HomelabDemoSignedOut` (loginscherm), `-HomelabDemoDark` / `-HomelabDemoLight`, `-HomelabDemoTab <tab>`, `-HomelabDemoShare` (doet alsof er een bankexport binnenkwam → bevestigingssheet in Actual).
- Fixtures: staan alleen versleuteld in git (`Fixtures/demo-fixtures.tar.gz.enc`). `scripts/fixtures.sh decrypt` zet ze in `Homelab/Resources/DemoFixtures/` (gitignored), `scripts/fixtures.sh encrypt` versleutelt na een wijziging opnieuw. Alleen in Debug (Release sluit `demo_*` uit via `EXCLUDED_SOURCE_FILE_NAMES`). Nieuw scherm met een nieuw endpoint? Voeg een fixture toe + regel in `demo_index.json` (`"GET /api/x/*": "demo_x.json"`). App-iconen: `demo_icon_<naam>.png` voor `/static/apps/icons/<naam>.png`.

**Nieuw scherm toevoegen aan de rondgang**: geef het element waarop getikt moet worden een `.accessibilityIdentifier("<prefix>-<id>")` (bestaand: `host-`, `hostrun-`, `run-`, `upload-`, `search-`, `msrun-`, `user-`, `account-button`, `settings-<pagina>`, `settings-photo`) en voeg in `ScreenshotTests` een `step` toe. Elke stap faalt zacht (ontbrekend element = log-regel "niet gevonden", run gaat door).

## Widgets (`HomelabWidgets`)

Beginscherm, vergrendelscherm en (iOS 26) CarPlay. Nederlandse UI, `containerBackground`, getinte/vibrante weergave via `widgetRenderingMode` + `widgetAccentable()`, bedragen `privacySensitive()`.

| Widget | Families | Inhoud | Tik → |
|---|---|---|---|
| Servers | small, medium, large, accessoryCircular/Rectangular/Inline | status (Alles in orde / N problemen / bezig), laatste + volgende update; medium + volste schijven (namen uit `/static/fleet/names.json`); large + problemen en recente runs | `<scheme>://servers`, per server `<scheme>://servers/host/<naam>` |
| Marktspeur | small, medium (`AppIntentConfiguration`, kies een zoekopdracht; leeg = eerste actieve) | #1 met foto, prijs, titel, kort oordeel; medium top 3 | `<scheme>://marktspeur/search/<id>` |
| Actual | small | laatste upload: status, bank, datum, "N ingedeeld door Claude" | `<scheme>://actual/upload/<id>` |

`AppRouter.handleOpenURL` zet bij zulke links de tab + `pendingLink`; de tab opent de sheet/het scherm.

**Gegevens.** De widget haalt zelf op (`WidgetLoader`, elke 30 min een nieuwe timeline, entries om de 10 min) met dezelfde tokens als de app. De app schrijft bij elke geladen tab een momentopname (`WidgetBridge` → `SnapshotStore`, JSON in de App Group) en laat de betreffende widget herladen als de inhoud veranderde. Is die momentopname < 5 min oud, dan gebruikt de widget hem zonder netwerk. Netwerkfout → bewaarde momentopname met "bijgewerkt x min geleden"; refresh-token geweigerd → momentopname + "Open de app om in te loggen" (de widget logt nooit uit; dat doet alleen de app). Bewust uitloggen wist de momentopnames. Eén vertaling API → momentopname: `WidgetDataBuilder` (app en widget). Advertentiefoto's: `WidgetImages` downloadt, verkleint en bewaart ze (widgets kunnen geen AsyncImage gebruiken).

**Tokens tussen processen.** `TokenStore.refresh` pakt een `flock`-slot in de gedeelde map, leest de nieuwste tokens uit de Keychain (heeft het andere proces net ververst, dan worden die gebruikt), ververst, schrijft terug. Bij een geweigerd refresh-token wordt eerst nog gekeken of de Keychain intussen nieuwere tokens heeft. `AuthManager.validAccessToken` leest de Keychain opnieuw als zijn eigen token bijna verloopt.

**Entitlements en sideloaden.** De build is ongetekend (`CODE_SIGNING_ALLOWED=NO`), dus Xcode zet geen entitlements in de binary. `scripts/ci-sign.sh` ondertekent daarom app en extensie ad-hoc (`codesign -s -`) met `Config/*.entitlements` (App Group `group.<app-bundle-id>`, ingevuld in CI). Sideload-tools lezen die ingebedde entitlements bij het opnieuw ondertekenen en registreren de App Group voor beide bundles (vaak hernoemd, bijv. met het team-ID erachter). Keychain-delen komt uit het provisioning-profiel van de tool (`<team>.*`); de app schrijft tokens expliciet in de groep `<team>.<app-bundle-id>` (= de standaardgroep van de app, dus bestaande logins blijven werken). Omdat namen na het opnieuw ondertekenen kunnen afwijken, bepaalt `SharedEnvironment` alles tijdens het draaien: bundle-id van de app (vanuit de extensie: twee mappen omhoog), team-ID (via een proefitem in de Keychain), App Group (eerste kandidaat waarvoor iOS een map geeft: `ALTAppGroups` uit Info.plist, `group.<huidige-id>`, `HLAppGroup`, telkens ook met `.<team>`). Geen App Group → beide gebruiken hun eigen cache (widget werkt nog, alleen zonder momentopnames van de app). Geen gedeelde Keychain → de widget toont de momentopname van de app met "Open de app om in te loggen".

Eisen aan de sideload-tool: app-extensies + App Groups (SideStore/AltStore: ja; met een gratis Apple-ID kost de widget een extra App ID, dus 2 van de 10 per week). Sideloadly: optie voor app-extensies niet uitzetten.

**Visual QA.** DEBUG-scherm `WidgetLab` (`-HomelabDemoWidgetLab`): elke widget op echt formaat (iPhone 6,3": small 170², medium 364×170, large 364×382, vergrendelscherm 76², 172×76, 257×26) met demo-fixtures, plus varianten (problemen, bezig, uitgelogd, offline). `scripts/shots.sh --trigger widgets light` → `10-widgets-NN`.
