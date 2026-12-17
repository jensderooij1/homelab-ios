import SwiftUI

/// Welke sheet er op de Servers-tab open is.
enum FleetSheet: Identifiable, Hashable {
    case run(Int)
    case host(String)

    var id: String {
        switch self {
        case .run(let id): "run-\(id)"
        case .host(let h): "host-\(h)"
        }
    }
}

/// Bevestiging voor een actie (hele vloot of één server).
struct FleetConfirm: Identifiable, Hashable {
    let action: FleetAction
    let host: String?
    var id: String { "\(action.rawValue)|\(host ?? "")" }
}

/// Gedeelde toestand van de Servers-tab: overzicht, geschiedenis, lopende acties en meldingen.
@Observable @MainActor
final class ServersStore {
    var overview: Loadable<FleetOverview> = .idle
    var runs: [FleetRun] = []
    var runsDone = false
    var runsShown = 5
    var loadingMore = false
    /// Actie die net is gestart (knoppen even uit tot de run in het overzicht staat).
    var busyAction: FleetAction?
    var sheet: FleetSheet?
    var toast: String?
    /// Verhogen = polling direct opnieuw starten (na een actie of terugkomen in de app).
    var pollGeneration = 0
    /// Wordt verhoogd na elke geslaagde verversing; open sheets laden dan mee.
    var refreshStamp = 0
    /// Na het starten van een actie de live-weergave openen zodra de run er is.
    private var openLiveWhenRunning = false
    private var toastTask: Task<Void, Never>?

    var thresholds: FleetThresholds { overview.value?.thresholds ?? FleetThresholds() }
    var running: FleetRun? { overview.value?.running }
    var isBusy: Bool { running != nil || busyAction != nil }

    func host(_ name: String) -> FleetHost? { overview.value?.hosts.first { $0.host == name } }

    var showMoreRunsButton: Bool {
        runsShown < runs.count || (!runsDone && runs.count >= 20)
    }

    // MARK: - Laden

    func load(_ api: APIClient) async {
        Task { await FleetNames.shared.load(api: api) }
        overview.beginLoading()
        do {
            async let ovData = api.fetch(.get, "/api/fleet/overview")
            async let pageData = api.fetch(.get, "/api/fleet/runs", query: [URLQueryItem(name: "limit", value: "20")])
            let (ovRaw, _) = try await ovData
            let (pageRaw, _) = try await pageData
            let o: FleetOverview = try FleetAPI.decode(ovRaw)
            let p: FleetRunsPage = try FleetAPI.decode(pageRaw)
            WidgetBridge.servers(overview: ovRaw, runs: pageRaw)
            overview = .loaded(o)
            // nieuwste 20 vervangen, eerder bijgeladen oudere runs bewaren
            let fresh = Set(p.runs.map(\.id))
            runs = p.runs + runs.dropFirst(20).filter { !fresh.contains($0.id) }
            refreshStamp += 1
            if openLiveWhenRunning, let r = o.running {
                openLiveWhenRunning = false
                sheet = .run(r.id)
            }
        } catch {
            overview.fail(error)
        }
    }

    /// Geschiedenis: eerst 5, "Meer laden" toont er telkens 10 bij (haalt zo nodig ouder op).
    func showMoreRuns(_ api: APIClient) async {
        let want = runsShown + 10
        if want > runs.count, !runsDone, let last = runs.last {
            loadingMore = true
            defer { loadingMore = false }
            do {
                let page: FleetRunsPage = try await api.get(
                    "/api/fleet/runs",
                    query: [URLQueryItem(name: "limit", value: "30"), URLQueryItem(name: "before", value: String(last.id))],
                    decoder: FleetAPI.decoder)
                runsDone = page.runs.count < 30
                let known = Set(runs.map(\.id))
                runs += page.runs.filter { !known.contains($0.id) }
            } catch {
                if !(error is CancellationError) { showToast("Laden mislukt: \(error.localizedDescription)") }
                return
            }
        }
        withAnimation(.smooth) { runsShown = min(want, runs.count) }
        Haptics.selection()
    }

    // MARK: - Acties

    func start(_ confirm: FleetConfirm, api: APIClient) async {
        busyAction = confirm.action
        var path = "/api/fleet/run/\(confirm.action.rawValue)"
        if let host = confirm.host {
            path += "/" + (host.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? host)
        }
        do {
            // De fleet-API eist precies deze CSRF-header (uit de buildconfiguratie); de backend laat hem ook toe.
            _ = try await api.fetch(.post, path, headers: ["X-Requested-With": AppConfig.fleetCSRF])
            Haptics.success()
            let what = switch confirm.action {
            case .disk: "Schijfcontrole gestart"
            case .check: "Proefdraai gestart"
            case .update: "Update gestart"
            }
            showToast(what + (confirm.host.map { " voor \(FleetFormat.hostName($0))" } ?? ""))
            openLiveWhenRunning = true
            try? await Task.sleep(for: .seconds(2.5))
            busyAction = nil
            pollGeneration += 1
        } catch {
            busyAction = nil
            if error is CancellationError { return }
            Haptics.error()
            let status = (error as? APIError)?.statusCode
            showToast(status == 409 ? "Er draait al een run" : "Starten mislukt: \(error.localizedDescription)")
            pollGeneration += 1
        }
    }

    // MARK: - Melding

    func showToast(_ text: String) {
        toastTask?.cancel()
        withAnimation(.spring(duration: 0.35)) { toast = text }
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { self?.toast = nil }
        }
    }
}

/// Zwevende melding onderaan (glas), zoals de toast in de webversie.
struct FleetToastModifier: ViewModifier {
    let store: ServersStore

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let text = store.toast {
                Text(text)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { withAnimation { store.toast = nil } }
                    .accessibilityAddTraits(.isStaticText)
            }
        }
    }
}

extension View {
    func fleetToast(_ store: ServersStore) -> some View { modifier(FleetToastModifier(store: store)) }
}
