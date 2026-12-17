import SwiftUI
import WidgetKit

/// Inhoud van de Servers-widget voor elke familie (zonder containerachtergrond; die zet de widget
/// zelf, of het Widget-lab in de app). `now` = moment van de timeline-entry.
struct ServersWidgetView: View {
    let snapshot: ServersSnapshot?
    let freshness: WidgetFreshness
    let family: WidgetFamily
    let now: Date

    var body: some View {
        if let s = snapshot {
            switch family {
            case .systemSmall: ServersSmall(s: s, freshness: freshness, now: now)
            case .systemMedium: ServersMedium(s: s, freshness: freshness, now: now)
            case .systemLarge, .systemExtraLarge: ServersLarge(s: s, freshness: freshness, now: now)
            case .accessoryCircular: ServersCircular(s: s)
            case .accessoryRectangular: ServersRectangular(s: s, freshness: freshness, now: now)
            case .accessoryInline: ServersInline(s: s)
            @unknown default: ServersSmall(s: s, freshness: freshness, now: now)
            }
        } else {
            WidgetPlaceholderView(title: "Servers", symbol: "server.rack", freshness: freshness, family: family)
        }
    }
}

extension ServersSnapshot {
    var color: Color {
        switch severity {
        case .ok, .empty: .green
        case .warn: .orange
        case .fail: .red
        case .running: .blue
        }
    }

    func diskColor(_ pct: Int?) -> Color {
        switch diskLevel(pct) {
        case 2: .red
        case 1: .orange
        default: .green
        }
    }
}

/// Status (icoon, titel, ondertitel) + laatste/volgende update. Basis van klein, middel en groot.
private struct ServersSummary: View {
    let s: ServersSnapshot
    let freshness: WidgetFreshness
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                WidgetStatusIcon(symbol: s.symbol, color: s.color)
                Spacer(minLength: 4)
                Image(systemName: "server.rack")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 6)
            Text(s.title)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let r = s.running {
                ProgressView(value: Double(r.done), total: Double(max(r.total, 1)))
                    .tint(.blue)
                    .padding(.vertical, 4)
                    .widgetAccentable()
            }
            Text(s.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 6)
            VStack(alignment: .leading, spacing: 2) {
                if freshness == .live {
                    meta("Laatst", s.lastUpdate, symbol: "clock.arrow.circlepath")
                } else {
                    WidgetStatusLine(freshness: freshness, updatedAt: s.updatedAt, now: now)
                }
                meta("Volgende", s.nextUpdate, symbol: "calendar")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func meta(_ label: String, _ date: Date?, symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 13)
            Text(label).foregroundStyle(.secondary)
            Text(date.map { WidgetFormat.when($0, now: now) } ?? "—")
                .fontWeight(.medium)
        }
        .font(.caption2)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

private struct ServersSmall: View {
    let s: ServersSnapshot
    let freshness: WidgetFreshness
    let now: Date

    var body: some View {
        ServersSummary(s: s, freshness: freshness, now: now)
            .widgetURL(s.problems.count == 1 ? WidgetLinks.host(s.problems[0].host) : WidgetLinks.servers)
    }
}

/// Voller dan andere: naam, percentage en balkje.
private struct ServersDiskList: View {
    let s: ServersSnapshot
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Opslag")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(s.hosts.prefix(count), id: \.host) { h in
                Link(destination: WidgetLinks.host(h.host) ?? URL(string: "about:blank")!) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(h.shortName)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Text(h.pct.map { "\($0)%" } ?? "—")
                                .monospacedDigit()
                                .fontWeight(.semibold)
                                .foregroundStyle(s.diskLevel(h.pct) > 0 ? s.diskColor(h.pct) : .primary)
                        }
                        .font(.caption)
                        WidgetBar(fraction: Double(h.pct ?? 0) / 100, color: s.diskColor(h.pct))
                    }
                    .foregroundStyle(.primary)
                }
                .tint(.primary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ServersMedium: View {
    let s: ServersSnapshot
    let freshness: WidgetFreshness
    let now: Date

    var body: some View {
        HStack(spacing: 16) {
            ServersSummary(s: s, freshness: freshness, now: now)
            ServersDiskList(s: s, count: 4)
        }
        .widgetURL(WidgetLinks.servers)
    }
}

private struct ServersLarge: View {
    let s: ServersSnapshot
    let freshness: WidgetFreshness
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                ServersSummary(s: s, freshness: freshness, now: now)
                ServersDiskList(s: s, count: 4)
            }
            .frame(height: 138)
            Divider()
            if !s.problems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    header("Problemen")
                    ForEach(Array(s.problems.prefix(2).enumerated()), id: \.offset) { _, p in
                        Link(destination: WidgetLinks.host(p.host) ?? URL(string: "about:blank")!) {
                            HStack(spacing: 8) {
                                Image(systemName: p.type == "disk" ? "internaldrive.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(p.type == "disk" ? .orange : .red)
                                    .frame(width: 18)
                                    .widgetAccentable()
                                Text(p.name).fontWeight(.medium).foregroundStyle(.primary).lineLimit(1)
                                Text(p.text).foregroundStyle(.secondary).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .font(.caption)
                        }
                        .tint(.primary)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                header("Recente runs")
                ForEach(s.recentRuns.prefix(s.problems.isEmpty ? 4 : 2), id: \.id) { r in
                    runRow(r)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(WidgetLinks.servers)
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func runRow(_ r: ServersSnapshot.Run) -> some View {
        let disk = r.kind == "disk"
        let (symbol, color): (String, Color) = switch r.state {
        case "running": ("arrow.triangle.2.circlepath", .blue)
        case "problems": (disk ? "internaldrive" : "arrow.down.to.line", .red)
        case "interrupted": ("xmark", .gray)
        case "check": ("magnifyingglass", .indigo)
        default: (disk ? "internaldrive" : "arrow.down.to.line", disk ? .indigo : .green)
        }
        let sub = [r.started.map { WidgetFormat.when($0, now: now) }, r.detail.isEmpty ? nil : r.detail]
            .compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 10) {
            WidgetIconTile(symbol: symbol, color: color, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.label).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if r.state == "problems" {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red).widgetAccentable()
            }
        }
    }
}

// MARK: - Vergrendelscherm

private struct ServersCircular: View {
    let s: ServersSnapshot

    var body: some View {
        Group {
            if let r = s.running {
                Gauge(value: Double(r.done), in: 0...Double(max(r.total, 1))) {
                    Image(systemName: "server.rack")
                } currentValueLabel: {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.title3.weight(.semibold))
                }
            } else {
                Gauge(value: Double(s.healthyCount), in: 0...Double(max(s.hostCount, 1))) {
                    Image(systemName: "server.rack")
                } currentValueLabel: {
                    if s.problems.isEmpty {
                        Image(systemName: "checkmark").font(.title2.weight(.bold))
                    } else {
                        Text("\(s.problems.count)").font(.title.weight(.bold)).monospacedDigit()
                    }
                }
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
        .widgetURL(WidgetLinks.servers)
    }
}

private struct ServersRectangular: View {
    let s: ServersSnapshot
    let freshness: WidgetFreshness
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label {
                Text("Servers")
            } icon: {
                Image(systemName: s.problems.isEmpty
                      ? (s.running != nil ? "arrow.triangle.2.circlepath" : "checkmark.circle.fill")
                      : "exclamationmark.triangle.fill")
            }
            .font(.headline)
            .widgetAccentable()
            Text(s.severity == .running ? "\(s.title) · \(s.subtitle)" : s.title)
                .font(.body)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Group {
                if freshness == .needsLogin {
                    Text("Open de app om in te loggen")
                } else {
                    Text("Update \(WidgetFormat.when(s.nextUpdate, now: now))")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(WidgetLinks.servers)
    }
}

private struct ServersInline: View {
    let s: ServersSnapshot

    var body: some View {
        Group {
            switch s.severity {
            case .running:
                Label("\(s.running?.label ?? "Run") \(s.running.map { "\($0.done)/\($0.total)" } ?? "")",
                      systemImage: "arrow.triangle.2.circlepath")
            case .ok, .empty:
                Label("Servers in orde", systemImage: "checkmark.circle")
            case .warn, .fail:
                Label(s.problems.count == 1 ? "1 serverprobleem" : "\(s.problems.count) serverproblemen",
                      systemImage: "exclamationmark.triangle")
            }
        }
        .widgetURL(WidgetLinks.servers)
    }
}
