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
Homelab/
  App/                       HomelabApp (entry), RootView + MainTabView, LoginView
  Core/
    Config/                  AppConfig (leest de buildconfiguratie uit Info.plist)
    Auth/                    AuthManager, OAuthConfig, Keychain, PKCE
    Networking/              APIClient, APIError, HTTPMethod, EmptyResponse/NoBody, JSONValue, DateParsing, RemoteCache
    Routing/                 AppRouter, AppTab
    Demo/                    DemoMode + DemoServer (launch-arg -HomelabDemo → fixtures i.p.v. netwerk)
    Account/                 .accountToolbar(), AccountSheet
  DesignSystem/              StatusBadge, EmptyStateView, LoadingView, ErrorBanner, Loadable, Formatting, Haptics, SheetToolbar (zie README.md daar)
  Features/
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
6. Geen derde-partij-packages, geen entitlements, geen extensies.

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
OAuth: publieke client (`HOMELAB_OAUTH_CLIENT_ID`), scopes `openid profile email offline_access`, redirect `<HOMELAB_URL_SCHEME>://oauth`, endpoints in `OAuthConfig` (onder `HOMELAB_AUTH_BASE`). Tokens (access/refresh/id + vervaltijd) staan als JSON in de Keychain (`kSecAttrAccessibleAfterFirstUnlock`). Refresh-token geweigerd (400/401) → automatisch uitgelogd. Netwerkfout bij verversen → `APIError.network`, blijft ingelogd. Feature-code hoeft AuthManager normaal niet aan te raken: `APIClient` regelt tokens.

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
- `RootView`: `LoginView` als uitgelogd, anders `MainTabView` (TabView met `Tab(..., value:)`, `.tabBarMinimizeBehavior(.onScrollDown)`).
- `.accountToolbar()` (Core/Account): initialen-knop rechtsboven → `AccountSheet` (gebruiker, versie, "Open webversie", "Uitloggen").
- Document types in Info.plist: `com.microsoft.excel.xls` en `public.comma-separated-values-text`, rank Alternate, `LSSupportsOpeningDocumentsInPlace = NO`. URL-scheme uit `HOMELAB_URL_SCHEME`.

## CI
`.github/workflows/build.yml` (runner `macos-26`, hoogste Xcode 26 via `xcode-select`): `scripts/ci-config.sh` (schrijft `Config/Private.xcconfig` uit het secret `HOMELAB_CONFIG`, faalt duidelijk als een secret of sleutel ontbreekt) → `brew install xcodegen` → `xcodegen generate` → `xcodebuild build -configuration Release` → `Payload/Homelab.app` zippen tot `Homelab.ipa` → versleuteld (`scripts/crypt.sh`, secret `DEMO_KEY`) als artifact `Homelab-ipa-enc` (3 dagen). Geen GitHub Releases. Build-nummer = `github.run_number`. Concurrency: per branch, oude run wordt geannuleerd. Lokaal is er geen Swift-compiler: CI is de compiler.

De repo is publiek, dus: logs tonen alleen Swift-diagnostiek en samenvattingen (`scripts/ci-log-summary.sh`); het volledige buildlog gaat bij een fout versleuteld mee (`build-log-enc`). Nooit configuratiewaarden, fixtures of screenshots naar de log schrijven (geen `cat`, geen `set -x`).

Secrets: `HOMELAB_CONFIG` (inhoud van `Config/Private.xcconfig`) en `DEMO_KEY` (sleutel voor fixtures en artifacts).

Swift: taalmodus 5 met `SWIFT_STRICT_CONCURRENCY=minimal` (pragmatisch). Core-types zijn `@MainActor`; roep ze aan vanuit views/`.task`.

Installeren: `scripts/fetch-ipa.sh /tmp/Homelab.ipa` (nieuwste geslaagde build op `main`, ontsleuteld) en daarna met SideStore/AltStore/Sideloadly (die ondertekenen opnieuw).

## Visual QA (screenshots)

Niemand hoeft een Mac te hebben om de UI te zien: de CI-job `screenshots` (zelfde workflow) bouwt Debug, start een iPhone 17 Pro-simulator (statusbalk 9:41) en draait `HomelabUITests/ScreenshotTests`, die elk scherm in licht, donker en (deels) xxxLarge-tekst fotografeert. Draait bij `workflow_dispatch` of bij een push met `[shots]` in de commitboodschap. Kost ~15-20 macOS-minuten: bundel je wijzigingen.

```bash
scripts/shots.sh --trigger   # nieuwe run op de huidige branch starten, wachten, downloaden
scripts/shots.sh             # nieuwste screenshots-run van deze branch downloaden (wacht als hij loopt)
scripts/shots.sh <run-id>    # specifieke run
```
Het artifact `screenshots-enc` is versleuteld; `shots.sh` ontsleutelt het. PNG's komen in `/tmp/shots-<branch>/` (max 1400 px hoog, namen als `02-servers-hostsheet-dark.png`, plus `test.log`) en zijn met de Read-tool te bekijken. Schijf is krap: `rm -rf /tmp/shots-*` als je klaar bent.

**Demomodus** (`Core/Demo/DemoMode.swift`), via launch-argumenten:
- `-HomelabDemo`: ingelogd als demogebruiker; `APIClient.raw` vraagt niets aan het netwerk maar `DemoServer`: `GET pad?query` → `demo_index.json` → fixture (exact met gesorteerde query, dan zonder query, dan met `*` per padsegment). Onbekende GET → 404, POST/PUT/PATCH/DELETE → `{"ok":true}`. Afbeeldingen (AsyncImage, Marktplaats-CDN) gaan wél over het echte netwerk.
- `-HomelabDemoSignedOut` (loginscherm), `-HomelabDemoDark` / `-HomelabDemoLight`, `-HomelabDemoTab <tab>`, `-HomelabDemoShare` (doet alsof er een bankexport binnenkwam → bevestigingssheet in Actual).
- Fixtures: staan alleen versleuteld in git (`Fixtures/demo-fixtures.tar.gz.enc`). `scripts/fixtures.sh decrypt` zet ze in `Homelab/Resources/DemoFixtures/` (gitignored), `scripts/fixtures.sh encrypt` versleutelt na een wijziging opnieuw. Alleen in Debug (Release sluit `demo_*` uit via `EXCLUDED_SOURCE_FILE_NAMES`). Nieuw scherm met een nieuw endpoint? Voeg een fixture toe + regel in `demo_index.json` (`"GET /api/x/*": "demo_x.json"`). App-iconen: `demo_icon_<naam>.png` voor `/static/apps/icons/<naam>.png`.

**Nieuw scherm toevoegen aan de rondgang**: geef het element waarop getikt moet worden een `.accessibilityIdentifier("<prefix>-<id>")` (bestaand: `host-`, `hostrun-`, `run-`, `upload-`, `search-`, `msrun-`, `user-`, `account-button`) en voeg in `ScreenshotTests` een `step` toe. Elke stap faalt zacht (ontbrekend element = log-regel "niet gevonden", run gaat door).
