import AppIntents
import UIKit
import SwiftUI
import WidgetKit

@main
struct HomelabWidgetBundle: WidgetBundle {
    var body: some Widget {
        ServersWidget()
        MarktspeurWidget()
        ActualWidget()
    }
}

/// Containerachtergrond: neutraal op het beginscherm, leeg op het vergrendelscherm.
private struct WidgetContainer<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder var content: (WidgetFamily) -> Content

    var body: some View {
        content(family)
            .containerBackground(for: .widget) {
                switch family {
                case .accessoryCircular, .accessoryRectangular, .accessoryInline: Color.clear
                default: WidgetBackground()
                }
            }
    }
}

// MARK: - Servers (beginscherm, vergrendelscherm, CarPlay)

struct ServersEntry: TimelineEntry {
    let date: Date
    let snapshot: ServersSnapshot?
    let freshness: WidgetFreshness
}

struct ServersProvider: TimelineProvider {
    func placeholder(in context: Context) -> ServersEntry {
        ServersEntry(date: .now, snapshot: WidgetSamples.servers, freshness: .live)
    }

    func getSnapshot(in context: Context, completion: @escaping (ServersEntry) -> Void) {
        if context.isPreview, SnapshotStore.servers == nil {
            completion(placeholder(in: context))
            return
        }
        Task {
            let (snap, freshness) = await WidgetLoader.servers()
            completion(ServersEntry(date: .now, snapshot: snap ?? (context.isPreview ? WidgetSamples.servers : nil),
                                    freshness: freshness))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ServersEntry>) -> Void) {
        Task {
            let (snap, freshness) = await WidgetLoader.servers()
            let (entries, next) = WidgetLoader.timeline({ ServersEntry(date: $0, snapshot: snap, freshness: freshness) },
                                                        freshness: freshness)
            completion(Timeline(entries: entries, policy: .after(next)))
        }
    }
}

struct ServersWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.servers, provider: ServersProvider()) { entry in
            WidgetContainer { family in
                ServersWidgetView(snapshot: entry.snapshot, freshness: entry.freshness, family: family, now: entry.date)
            }
        }
        .configurationDisplayName("Servers")
        .description("Status van je servers, de laatste en volgende update en de volste schijven.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Marktspeur (configureerbaar)

struct MarktspeurSearchEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Zoekopdracht"
    static var defaultQuery = MarktspeurSearchQuery()

    var id: Int
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct MarktspeurSearchQuery: EntityQuery {
    func entities(for identifiers: [Int]) async throws -> [MarktspeurSearchEntity] {
        var known = Self.cached()
        if !identifiers.allSatisfy({ id in known.contains { $0.id == id } }) { known = await Self.fetch() }
        return known.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [MarktspeurSearchEntity] {
        let fetched = await Self.fetch()
        return fetched
    }

    private static func cached() -> [MarktspeurSearchEntity] {
        (SnapshotStore.marktspeur?.searches ?? []).map { MarktspeurSearchEntity(id: $0.id, name: $0.name) }
    }

    private static func fetch() async -> [MarktspeurSearchEntity] {
        if let list = try? await WidgetFetcher.json("/api/searches") {
            SnapshotStore.save(WidgetDataBuilder.marktspeur(list: list, previous: SnapshotStore.marktspeur), "marktspeur")
        }
        return cached()
    }
}

struct MarktspeurWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Zoekopdracht"
    static var description = IntentDescription("Kies welke zoekopdracht de widget toont. Leeg = de eerste actieve.")

    @Parameter(title: "Zoekopdracht")
    var search: MarktspeurSearchEntity?
}

struct MarktspeurEntry: TimelineEntry {
    let date: Date
    let search: MarktspeurSnapshot.Search?
    let images: [String: UIImage]
    let freshness: WidgetFreshness
    let updatedAt: Date?
}

struct MarktspeurProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MarktspeurEntry {
        MarktspeurEntry(date: .now, search: WidgetSamples.marktspeur, images: [:], freshness: .live, updatedAt: nil)
    }

    func snapshot(for configuration: MarktspeurWidgetIntent, in context: Context) async -> MarktspeurEntry {
        if context.isPreview, SnapshotStore.marktspeur == nil { return placeholder(in: context) }
        return await load(configuration, family: context.family, date: .now).0
    }

    func timeline(for configuration: MarktspeurWidgetIntent, in context: Context) async -> Timeline<MarktspeurEntry> {
        let (entry, freshness) = await load(configuration, family: context.family, date: .now)
        let (entries, next) = WidgetLoader.timeline({
            MarktspeurEntry(date: $0, search: entry.search, images: entry.images, freshness: entry.freshness,
                            updatedAt: entry.updatedAt)
        }, freshness: freshness)
        return Timeline(entries: entries, policy: .after(next))
    }

    private func load(_ configuration: MarktspeurWidgetIntent, family: WidgetFamily, date: Date) async -> (MarktspeurEntry, WidgetFreshness) {
        let (snap, freshness) = await WidgetLoader.marktspeur(searchID: configuration.search?.id)
        let search = snap?.search(configuration.search?.id)
        let count = family == .systemMedium ? 3 : 1
        let urls = (search?.items.prefix(count) ?? []).compactMap(\.imageURL)
        let images = await WidgetImages.load(urls, maxPixels: family == .systemMedium ? 240 : 420)
        return (MarktspeurEntry(date: date, search: search, images: images, freshness: freshness,
                                updatedAt: snap?.updatedAt), freshness)
    }
}

struct MarktspeurWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.marktspeur, intent: MarktspeurWidgetIntent.self,
                               provider: MarktspeurProvider()) { entry in
            WidgetContainer { family in
                MarktspeurWidgetView(search: entry.search, images: entry.images, freshness: entry.freshness,
                                     updatedAt: entry.updatedAt, family: family, now: entry.date)
            }
        }
        .configurationDisplayName("Marktspeur")
        .description("De beste vondst (of top 3) van een zoekopdracht.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

// MARK: - Actual

struct ActualEntry: TimelineEntry {
    let date: Date
    let snapshot: ActualSnapshot?
    let freshness: WidgetFreshness
}

struct ActualProvider: TimelineProvider {
    func placeholder(in context: Context) -> ActualEntry {
        ActualEntry(date: .now, snapshot: WidgetSamples.actual, freshness: .live)
    }

    func getSnapshot(in context: Context, completion: @escaping (ActualEntry) -> Void) {
        if context.isPreview, SnapshotStore.actual == nil {
            completion(placeholder(in: context))
            return
        }
        Task {
            let (snap, freshness) = await WidgetLoader.actual()
            completion(ActualEntry(date: .now, snapshot: snap, freshness: freshness))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ActualEntry>) -> Void) {
        Task {
            let (snap, freshness) = await WidgetLoader.actual()
            let (entries, next) = WidgetLoader.timeline({ ActualEntry(date: $0, snapshot: snap, freshness: freshness) },
                                                        freshness: freshness)
            completion(Timeline(entries: entries, policy: .after(next)))
        }
    }
}

struct ActualWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.actual, provider: ActualProvider()) { entry in
            WidgetContainer { family in
                ActualWidgetView(snapshot: entry.snapshot, freshness: entry.freshness, family: family, now: entry.date)
            }
        }
        .configurationDisplayName("Actual")
        .description("De laatste bankimport en wat Claude heeft ingedeeld.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Voorbeelden (widgetgalerij / placeholder), generiek

enum WidgetSamples {
    static var servers: ServersSnapshot {
        let hosts = [("web", "Webserver", 72), ("media", "Media", 64), ("backup", "Back-up", 51), ("db", "Database", 38)]
        return ServersSnapshot(
            updatedAt: .now, hostCount: 12, severity: .ok, problems: [], running: nil,
            lastUpdate: .now.addingTimeInterval(-86_400), lastUpdateSummary: "14 pakketten · 3 containers",
            nextUpdate: .now.addingTimeInterval(3 * 86_400),
            hosts: hosts.map { .init(host: $0.0, name: $0.1, shortName: $0.1, pct: $0.2) },
            warn: 80, crit: 90, recentRuns: [])
    }

    static var marktspeur: MarktspeurSnapshot.Search {
        .init(id: 0, name: "Zoekopdracht", active: true, newInTop: 0, nextRun: nil, reportAt: nil, items: [
            .init(id: "1", title: "Racefiets", priceCents: 45_000, priceType: nil, city: "", imageURL: nil,
                  verdict: "Goede staat voor een nette prijs.", score: 78, isNew: false),
        ])
    }

    static var actual: ActualSnapshot {
        ActualSnapshot(updatedAt: .now, latest: ActualSnapshot.Upload(id: 0, status: "ok", bank: "Bank", date: .now, filename: "export.csv",
                                                     added: 24, aiCount: 9, skipped: false, error: nil))
    }
}
