import XCTest

/// Loopt elk scherm van de app langs in demomodus (`-HomelabDemo`, fixtures i.p.v. netwerk) en bewaart
/// screenshots als attachments (`NN-tab-scherm-licht|donker`). Wordt door de CI-job `screenshots`
/// geëxporteerd; zie "Visual QA" in ARCHITECTURE.md.
///
/// Robuust: elke stap is een eigen activiteit; ontbreekt een element, dan wordt dat gelogd en gaat
/// de run door (geen harde failure), zodat één kapot scherm de rest niet blokkeert.
final class ScreenshotTests: XCTestCase {
    private var app: XCUIApplication!
    private var scheme = "light"

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: - Tests (één per kleurmodus; elke tab in een verse launch)

    /// Filter via CI (workflow_dispatch-inputs → TEST_RUNNER_SHOTS_TAB / TEST_RUNNER_SHOTS_MODES):
    /// SHOTS_TAB = apps|servers|actual|marktspeur|gebruikers|settings|login|lab|widgets of komma-lijst (leeg = alles behalve lab/widgets),
    /// SHOTS_MODES = komma-lijst van light,dark,xxxl (leeg = alles). Scheelt veel macOS-minuten.
    private var onlyTab: String? {
        let v = ProcessInfo.processInfo.environment["SHOTS_TAB"] ?? ""
        return v.isEmpty || v == "all" ? nil : v
    }
    private func modeEnabled(_ m: String) -> Bool {
        let v = ProcessInfo.processInfo.environment["SHOTS_MODES"] ?? ""
        return v.isEmpty || v == "all" || v.split(separator: ",").map(String.init).contains(m)
    }

    func test1Light() throws { try XCTSkipUnless(modeEnabled("light")); walkAll(scheme: "light") }
    func test2Dark() throws { try XCTSkipUnless(modeEnabled("dark")); walkAll(scheme: "dark") }

    /// Grootste gewone Dynamic Type-maat (xxxLarge) op een paar representatieve schermen.
    func test3LargeText() throws {
        try XCTSkipUnless(modeEnabled("xxxl") && (onlyTab == nil || (ProcessInfo.processInfo.environment["SHOTS_MODES"] ?? "").contains("xxxl")))
        scheme = "xxxl"
        let extra = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        launch(tab: "apps", extra: extra)
        shot("01-apps-top")
        step("settings") {
            tapIfPresent(app.buttons["account-button"])
            shot("06-settings-top")
            dismissSheet()
        }
        launch(tab: "servers", extra: extra)
        shot("02-servers-top")
        swipeUp(); shot("02-servers-scrolled")
        launch(tab: "actual", extra: extra)
        shot("03-actual-top")
        launch(tab: "marktspeur", extra: extra)
        shot("04-marktspeur-top")
        launch(tab: "gebruikers", extra: extra)
        shot("05-gebruikers-top")
        launch(signedOut: true, extra: extra)
        shot("00-login")
    }

    private func walkAll(scheme: String) {
        self.scheme = scheme
        // SHOTS_TAB mag ook een komma-lijst zijn ("servers,gebruikers"); "lab" alleen expliciet.
        let tabs = onlyTab.map { $0.split(separator: ",").map(String.init) }
        func want(_ t: String) -> Bool { tabs == nil || tabs!.contains(t) }
        if want("login") { step("login") { launch(signedOut: true); shot("00-login") } }
        if want("apps") { step("apps") { walkApps() } }
        if want("servers") { step("servers") { walkServers() } }
        if want("actual") { step("actual") { walkActual() } }
        if want("marktspeur") { step("marktspeur") { walkMarktspeur() } }
        if want("gebruikers") { step("gebruikers") { walkGebruikers() } }
        if want("settings") { step("settings") { walkSettings() } }
        // DEBUG-lab (alleen expliciet: SHOTS_TAB=lab)
        if tabs?.contains("lab") == true { step("lab") { walkLab() } }
        // Widget-lab (alleen expliciet: SHOTS_TAB=widgets)
        if tabs?.contains("widgets") == true { step("widgets") { walkWidgets() } }
    }

    // MARK: - Tabs

    private func walkApps() {
        launch(tab: "apps")
        shot("01-apps-top")
        step("apps scrolled") { swipeUp(); shot("01-apps-scrolled"); swipeUp(); shot("01-apps-bottom") }
        step("apps search") {
            let field = app.searchFields.firstMatch
            if !field.exists { app.swipeDown() }
            if tapIfPresent(app.searchFields.firstMatch) {
                app.typeText("jelly")
                shot("01-apps-search")
            }
        }
    }

    private func walkServers() {
        launch(tab: "servers")
        shot("02-servers-top")
        swipeUp(); shot("02-servers-scrolled")
        swipeUp(); shot("02-servers-scrolled2")
        swipeUp(); swipeUp(); shot("02-servers-bottom")

        step("host sheet") {
            launch(tab: "servers")
            let host = element(prefix: "host-")
            scrollTo(host)
            if tapIfPresent(host) {
                shot("02-servers-hostsheet")
                swipeUp(); shot("02-servers-hostsheet-scrolled")
                swipeUp(); shot("02-servers-hostsheet-scrolled2")
                // Run vanuit de host-historie
                let link = element(prefix: "hostrun-")
                scrollTo(link)
                if tapIfPresent(link) {
                    shot("02-servers-hostsheet-run")
                    goBack()
                }
                dismissSheet()
            }
        }
        step("run sheet") {
            launch(tab: "servers")
            let run = element(prefix: "run-")
            scrollTo(run)
            if tapIfPresent(run) {
                shot("02-servers-runsheet")
                swipeUp(); shot("02-servers-runsheet-scrolled")
                let log = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Logboek'")).firstMatch
                scrollTo(log)
                if tapIfPresent(log) {
                    shot("02-servers-runlog")
                    goBack()
                }
                dismissSheet()
            }
        }
        step("confirm sheet") {
            launch(tab: "servers")
            if tapIfPresent(app.buttons["Nu bijwerken"]) {
                shot("02-servers-confirm-update")
                dismissSheet()
            }
            if tapIfPresent(app.buttons["Schijfcontrole"]) {
                shot("02-servers-confirm-disk")
                dismissSheet()
            }
        }
    }

    private func walkActual() {
        launch(tab: "actual")
        shot("03-actual-top")
        swipeUp(); shot("03-actual-scrolled")
        step("upload detail") {
            launch(tab: "actual")
            let row = element(prefix: "upload-")
            scrollTo(row)
            if tapIfPresent(row) {
                pause(1)
                shot("03-actual-upload")
                swipeUp(); shot("03-actual-upload-scrolled")
                swipeUp(); swipeUp(); shot("03-actual-upload-bottom")
            }
        }
        step("share sheet") {
            launch(tab: "actual", extra: ["-HomelabDemoShare"])
            pause(1)
            shot("03-actual-sharesheet")
            dismissSheet()
        }
        step("bank choice") {
            launch(tab: "actual", extra: ["-HomelabDemoBankChoice"])
            pause(1)
            shot("03-actual-bankchoice")
            dismissSheet()
        }
    }

    private func walkMarktspeur() {
        launch(tab: "marktspeur")
        pause(1)
        shot("04-marktspeur-top")
        swipeUp(); shot("04-marktspeur-scrolled")

        step("new search sheet") {
            if tapIfPresent(app.buttons["Nieuwe zoekopdracht"]) {
                shot("04-marktspeur-newsearch")
                swipeUp(); shot("04-marktspeur-newsearch-scrolled")
                dismissSheet()
                // "Wijzigingen verwerpen?" kan verschijnen
                tapIfPresent(app.buttons["Verwerp"], timeout: 1)
            }
        }
        step("search detail") {
            launch(tab: "marktspeur")
            let row = element(prefix: "search-")
            if tapIfPresent(row) {
                pause(3) // advertentiefoto's laden
                shot("04-marktspeur-detail-top")
                swipeUp(); pause(1); shot("04-marktspeur-detail-top-scrolled")
                swipeUp(); swipeUp(); pause(1); shot("04-marktspeur-detail-top-bottom")

                swipeDown(times: 6)
                if tapSegment("Alles") {
                    pause(3)
                    shot("04-marktspeur-detail-alles")
                    swipeUp(); pause(2); shot("04-marktspeur-detail-alles-scrolled")
                    swipeDown(times: 6)
                }
                if tapSegment("Historie") {
                    pause(1)
                    shot("04-marktspeur-detail-historie")
                    let run = element(prefix: "msrun-")
                    if tapIfPresent(run) {
                        pause(1)
                        shot("04-marktspeur-run")
                        swipeUp(); shot("04-marktspeur-run-scrolled")
                        goBack()
                    }
                    swipeDown(times: 6)
                }
                if tapSegment("Opdracht") {
                    shot("04-marktspeur-detail-opdracht")
                    swipeUp(); shot("04-marktspeur-detail-opdracht-scrolled")
                    swipeDown(times: 6)
                }
                if tapIfPresent(app.buttons["Meer"]) {
                    shot("04-marktspeur-detail-menu")
                    if tapIfPresent(app.buttons["Bewerken"]) {
                        pause(1)
                        shot("04-marktspeur-editsheet")
                        dismissSheet()
                        tapIfPresent(app.buttons["Verwerp"], timeout: 1)
                    }
                }
                if tapIfPresent(app.buttons["Meer"]), tapIfPresent(app.buttons["Zoekplan aanpassen"]) {
                    pause(1)
                    shot("04-marktspeur-plansheet")
                    swipeUp(); shot("04-marktspeur-plansheet-scrolled")
                    dismissSheet()
                }
            }
        }
    }

    private func walkLab() {
        launch(extra: ["-HomelabDemoBandLab"])
        shot("09-lab-top")
        swipeUp(); shot("09-lab-scrolled")
    }

    /// Alle widgets op echt formaat (DEBUG-scherm `WidgetLab`), van boven naar beneden.
    private func walkWidgets() {
        launch(extra: ["-HomelabDemoWidgetLab"])
        pause(4) // advertentiefoto's downloaden
        shot("10-widgets-01")
        for i in 2...8 {
            swipeUp()
            shot(String(format: "10-widgets-%02d", i))
        }
    }

    private func walkGebruikers() {
        launch(tab: "gebruikers")
        shot("05-gebruikers-top")
        swipeUp(); shot("05-gebruikers-scrolled")
        swipeUp(); swipeUp(); shot("05-gebruikers-bottom")
        step("user detail") {
            launch(tab: "gebruikers")
            let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'user-'"))
            let target = rows.count > 1 ? rows.element(boundBy: 1) : rows.firstMatch
            if tapIfPresent(target) {
                pause(1)
                shot("05-gebruikers-detail")
                swipeUp(); shot("05-gebruikers-detail-scrolled")
                swipeUp(); swipeUp(); shot("05-gebruikers-detail-bottom")
            }
        }
        step("add sheet") {
            launch(tab: "gebruikers")
            if tapIfPresent(app.buttons["Persoon toevoegen"]) {
                shot("05-gebruikers-add")
                swipeUp(); shot("05-gebruikers-add-scrolled")
                dismissSheet()
            }
        }
    }

    /// Instellingen (avatar rechtsboven) en al zijn subpagina's.
    private func walkSettings() {
        launch(tab: "gebruikers")
        shot("06-settings-toolbar")
        guard tapIfPresent(app.buttons["account-button"]) else { return }
        pause(1)
        shot("06-settings-top")
        // Niet omlaag vegen: dat sluit de sheet. Pagina's staan van boven naar beneden, dus alleen omhoog scrollen.
        step("photo menu") {
            if tapIfPresent(element(prefix: "settings-photo")) {
                shot("06-settings-photomenu")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
                pause(1)
            }
        }
        for page in ["claude", "search", "mail", "notify", "invitemail", "widgets"] {
            step("settings \(page)") {
                let link = element(prefix: "settings-\(page)")
                scrollTo(link)
                if tapIfPresent(link) {
                    pause(1)
                    shot("06-settings-\(page)")
                    if ["mail", "invitemail", "widgets"].contains(page) {
                        swipeUp(); swipeUp(); shot("06-settings-\(page)-bottom")
                    }
                    goBack()
                }
            }
        }
        swipeUp(); swipeUp(); shot("06-settings-bottom")
    }

    // MARK: - Hulpjes

    private func launch(tab: String? = nil, signedOut: Bool = false, extra: [String] = []) {
        app?.terminate()
        app = XCUIApplication()
        var args = [signedOut ? "-HomelabDemoSignedOut" : "-HomelabDemo",
                    scheme == "dark" ? "-HomelabDemoDark" : "-HomelabDemoLight"]
        if let tab { args += ["-HomelabDemoTab", tab] }
        app.launchArguments = args + extra
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 10)
        pause(1.5)
    }

    private func step(_ name: String, _ body: () -> Void) {
        XCTContext.runActivity(named: name) { _ in body() }
    }

    private func shot(_ name: String) {
        pause(0.6) // animaties uitlaten lopen
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)-\(scheme)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func element(prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    @discardableResult
    private func tapIfPresent(_ query: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let element = query.firstMatch
        guard element.waitForExistence(timeout: timeout) else {
            XCTContext.runActivity(named: "niet gevonden: \(element.debugDescription.prefix(120))") { _ in }
            return false
        }
        if element.isHittable {
            element.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        pause(1)
        return true
    }

    private func tapSegment(_ title: String) -> Bool {
        let seg = app.segmentedControls.buttons[title]
        if seg.exists { return tapIfPresent(seg) }
        return tapIfPresent(app.buttons[title], timeout: 2)
    }

    /// Scrolt (max 6x) tot het element zichtbaar is.
    private func scrollTo(_ element: XCUIElement) {
        var tries = 0
        while tries < 6 && !(element.exists && element.isHittable) {
            swipeUp()
            tries += 1
        }
    }

    private func swipeUp() {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.3)
        pause(0.5)
    }

    private func swipeDown(times: Int = 1) {
        for _ in 0..<times {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.1)
        }
        pause(0.5)
    }

    private func dismissSheet() {
        for label in ["Annuleren", "Sluiten", "Close", "Cancel"] {
            let b = app.navigationBars.buttons[label].firstMatch
            if b.exists && b.isHittable { b.tap(); pause(1); return }
        }
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))
        top.press(forDuration: 0.05, thenDragTo: bottom)
        pause(1)
    }

    private func goBack() {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.exists && back.isHittable { back.tap() }
        pause(1)
    }

    private func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }
}
