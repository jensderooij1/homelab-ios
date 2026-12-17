#if DEBUG
import SwiftUI
import UIKit
import WidgetKit

/// DEBUG-only: alle widgets op hun echte formaat (iPhone 6,3"), met demo-fixtures, voor Visual QA.
/// Starten met launch-argument `-HomelabDemoWidgetLab` (naast `-HomelabDemo`).
/// Zelfde views als de widget-extensie; de containerachtergrond en -vorm doet `LabWidgetFrame` na.
struct WidgetLab: View {
    @State private var data: LabData?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            if let d = data {
                VStack(alignment: .leading, spacing: 18) {
                    section("Servers")
                    HStack(spacing: 24) {
                        small { ServersWidgetView(snapshot: d.servers, freshness: .live, family: .systemSmall, now: d.now) }
                        small { ServersWidgetView(snapshot: d.serversProblems, freshness: .cached, family: .systemSmall, now: d.now) }
                    }
                    medium { ServersWidgetView(snapshot: d.servers, freshness: .live, family: .systemMedium, now: d.now) }
                    medium { ServersWidgetView(snapshot: d.serversRunning, freshness: .needsLogin, family: .systemMedium, now: d.now) }
                    large { ServersWidgetView(snapshot: d.serversProblems, freshness: .live, family: .systemLarge, now: d.now) }
                    large { ServersWidgetView(snapshot: d.servers, freshness: .live, family: .systemLarge, now: d.now) }

                    section("Marktspeur")
                    HStack(spacing: 24) {
                        small(margins: false) {
                            MarktspeurWidgetView(search: d.search, images: d.images, freshness: .live, updatedAt: d.now,
                                                 family: .systemSmall, now: d.now)
                        }
                        small(margins: false) {
                            MarktspeurWidgetView(search: d.search2, images: d.images, freshness: .cached,
                                                 updatedAt: d.now.addingTimeInterval(-50 * 60), family: .systemSmall, now: d.now)
                        }
                    }
                    medium(margins: false) {
                        MarktspeurWidgetView(search: d.search, images: d.images, freshness: .live, updatedAt: d.now,
                                             family: .systemMedium, now: d.now)
                    }

                    section("Actual")
                    HStack(spacing: 24) {
                        small { ActualWidgetView(snapshot: d.actual, freshness: .live, family: .systemSmall, now: d.now) }
                        small { ActualWidgetView(snapshot: d.actualError, freshness: .cached, family: .systemSmall, now: d.now) }
                    }

                    section("Vergrendelscherm")
                    lockScreen(d)

                    section("Leeg / uitgelogd")
                    HStack(spacing: 24) {
                        small { ServersWidgetView(snapshot: nil, freshness: .needsLogin, family: .systemSmall, now: d.now) }
                        small(margins: false) {
                            MarktspeurWidgetView(search: nil, images: [:], freshness: .live, updatedAt: nil,
                                                 family: .systemSmall, now: d.now)
                        }
                    }
                }
                .padding(.horizontal, 19)
                .padding(.vertical, 12)
            } else {
                ProgressView("Widgets laden…").padding(.top, 200)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .task { data = await LabData.load() }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.title3.weight(.bold)).padding(.top, 6)
    }

    private func small<C: View>(margins: Bool = true, @ViewBuilder _ c: () -> C) -> some View {
        LabWidgetFrame(width: 170, height: 170, margins: margins, content: c())
    }

    private func medium<C: View>(margins: Bool = true, @ViewBuilder _ c: () -> C) -> some View {
        LabWidgetFrame(width: 364, height: 170, margins: margins, content: c())
    }

    private func large<C: View>(margins: Bool = true, @ViewBuilder _ c: () -> C) -> some View {
        LabWidgetFrame(width: 364, height: 382, margins: margins, content: c())
    }

    /// Vergrendelschermwidgets op een "achtergrondfoto", wit zoals de vibrante weergave.
    private func lockScreen(_ d: LabData) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                accessory(76, 76) { ServersWidgetView(snapshot: d.servers, freshness: .live, family: .accessoryCircular, now: d.now) }
                accessory(76, 76) { ServersWidgetView(snapshot: d.serversProblems, freshness: .live, family: .accessoryCircular, now: d.now) }
                accessory(76, 76) { ServersWidgetView(snapshot: d.serversRunning, freshness: .live, family: .accessoryCircular, now: d.now) }
            }
            accessory(172, 76) { ServersWidgetView(snapshot: d.servers, freshness: .live, family: .accessoryRectangular, now: d.now) }
            accessory(172, 76) { ServersWidgetView(snapshot: d.serversProblems, freshness: .live, family: .accessoryRectangular, now: d.now) }
            accessory(257, 26) { ServersWidgetView(snapshot: d.servers, freshness: .live, family: .accessoryInline, now: d.now) }
            accessory(257, 26) { ServersWidgetView(snapshot: d.serversProblems, freshness: .live, family: .accessoryInline, now: d.now) }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(red: 0.16, green: 0.22, blue: 0.42), Color(red: 0.45, green: 0.25, blue: 0.45)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private func accessory<C: View>(_ w: CGFloat, _ h: CGFloat, @ViewBuilder _ c: () -> C) -> some View {
        c()
            .foregroundStyle(.white)
            .frame(width: w, height: h, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [3])))
    }
}

/// Doet de widgetcontainer na: achtergrond, afgeronde vorm (ook voor `ContainerRelativeShape`) en marges.
private struct LabWidgetFrame<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    let margins: Bool
    let content: Content

    var body: some View {
        content
            .padding(margins ? 16 : 0)
            .frame(width: width, height: height)
            .background(WidgetBackground())
            .containerShape(.rect(cornerRadius: 22, style: .continuous))
            .clipShape(.rect(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
    }
}

/// Demo-momentopnames uit de fixtures (zelfde builder als de widget), plus een paar varianten.
private struct LabData {
    var now = Date()
    var servers: ServersSnapshot
    var serversProblems: ServersSnapshot
    var serversRunning: ServersSnapshot
    var search: MarktspeurSnapshot.Search?
    var search2: MarktspeurSnapshot.Search?
    var images: [String: UIImage]
    var actual: ActualSnapshot
    var actualError: ActualSnapshot

    static func fixture(_ path: String) -> JSONValue {
        let url = URL(string: path, relativeTo: AppConfig.baseURL)!.absoluteURL
        let (data, _) = DemoServer.respond(to: URLRequest(url: url))
        return (try? JSONDecoder().decode(JSONValue.self, from: data)) ?? .null
    }

    @MainActor
    static func load() async -> LabData {
        let namesData = DemoServer.respond(to: URLRequest(url: URL(string: "/static/fleet/names.json", relativeTo: AppConfig.baseURL)!.absoluteURL)).0
        let names = WidgetDataBuilder.HostNames(data: namesData)
        let servers = WidgetDataBuilder.servers(overview: fixture("/api/fleet/overview"),
                                                runs: fixture("/api/fleet/runs?limit=20"), names: names)

        var problems = servers
        if servers.hosts.count >= 2 {
            let a = servers.hosts[0], b = servers.hosts[1]
            problems.problems = [
                .init(host: a.host, name: a.name, type: "disk", text: "schijf \(a.pct ?? 0)% vol"),
                .init(host: b.host, name: b.name, type: "unreachable", text: "niet bereikbaar"),
            ]
            problems.hosts[0].pct = 91
            problems.hosts[1].pct = 83
            problems.severity = .fail
            if !problems.recentRuns.isEmpty { problems.recentRuns[0].state = "problems" }
        }
        var running = servers
        running.severity = .running
        running.running = ServersSnapshot.Running(label: "Update-ronde", done: 6, total: max(servers.hostCount, 1))

        var snap = WidgetDataBuilder.marktspeur(list: fixture("/api/searches"), previous: nil)
        if let first = snap.searches.first,
           let merged = WidgetDataBuilder.merging(detail: fixture("/api/searches/\(first.id)"), into: snap) {
            snap = merged
        }
        let search = snap.search(nil)
        let search2 = snap.searches.first { $0.id != search?.id } ?? search
        let urls = ((search?.items ?? []) + (search2?.items.prefix(1) ?? [])).compactMap(\.imageURL)
        let images = await WidgetImages.load(urls)

        let actual = WidgetDataBuilder.actual(uploads: fixture("/api/fleet/uploads"))
        var actualError = actual
        actualError.updatedAt = Date().addingTimeInterval(-25 * 60)
        if var u = actualError.latest {
            u.status = "error"
            u.error = "Kolom met bedragen niet gevonden in het bestand"
            actualError.latest = u
        }
        return LabData(servers: servers, serversProblems: problems, serversRunning: running, search: search,
                       search2: search2, images: images, actual: actual, actualError: actualError)
    }
}
#endif
