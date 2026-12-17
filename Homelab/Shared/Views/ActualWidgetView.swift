import SwiftUI
import WidgetKit

/// Inhoud van de Actual-widget (klein): laatste upload.
struct ActualWidgetView: View {
    let snapshot: ActualSnapshot?
    let freshness: WidgetFreshness
    let family: WidgetFamily
    let now: Date

    var body: some View {
        if let s = snapshot, let u = s.latest {
            content(s, u)
                .widgetURL(WidgetLinks.upload(u.id))
        } else {
            WidgetPlaceholderView(title: "Actual", symbol: "eurosign.circle", freshness: freshness, family: family)
                .widgetURL(WidgetLinks.actual)
        }
    }

    private func content(_ s: ActualSnapshot, _ u: ActualSnapshot.Upload) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                WidgetIconTile(symbol: "eurosign", color: .green, size: 30)
                Spacer(minLength: 4)
                Image(systemName: statusSymbol(u))
                    .font(.title3)
                    .foregroundStyle(statusColor(u))
                    .widgetAccentable()
            }
            Spacer(minLength: 6)
            Text(u.statusLabel)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text([u.bank, WidgetFormat.when(u.date, now: now)].compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 6)
            VStack(alignment: .leading, spacing: 2) {
                details(u)
                if freshness != .live {
                    WidgetStatusLine(freshness: freshness, updatedAt: s.updatedAt, now: now)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func details(_ u: ActualSnapshot.Upload) -> some View {
        switch u.status {
        case "ok" where !u.skipped:
            if u.aiCount > 0 {
                Label {
                    Text("\(u.aiCount) ingedeeld door Claude")
                } icon: {
                    Image(systemName: "sparkles")
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.purple)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .privacySensitive()
                .widgetAccentable()
            }
            Text(u.added == 0 ? "Geen nieuwe transacties"
                 : u.added == 1 ? "1 nieuwe transactie" : "\(u.added) nieuwe transacties")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .privacySensitive()
        case "error":
            Text(u.error ?? "Import mislukt")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        default:
            Text(u.skipped ? "Onbekende rekening" : u.filename)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func statusSymbol(_ u: ActualSnapshot.Upload) -> String {
        if u.skipped { return "exclamationmark.triangle.fill" }
        if u.isBusy { return "clock.fill" }
        switch u.status {
        case "ok": return "checkmark.circle.fill"
        case "error": return "xmark.octagon.fill"
        default: return "exclamationmark.triangle.fill"
        }
    }

    private func statusColor(_ u: ActualSnapshot.Upload) -> Color {
        if u.skipped { return .orange }
        if u.isBusy { return .blue }
        switch u.status {
        case "ok": return .green
        case "error": return .red
        default: return .orange
        }
    }
}
