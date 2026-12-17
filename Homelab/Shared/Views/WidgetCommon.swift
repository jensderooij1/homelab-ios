import SwiftUI
import UIKit
import WidgetKit

/// Achtergrond van alle widgets (wit / donkergrijs, zoals de widgets van Apple).
struct WidgetBackground: View {
    var body: some View { Color(uiColor: .secondarySystemGroupedBackground) }
}

/// Regel onderaan als de gegevens niet live zijn: "bijgewerkt 12 min geleden" of "Open de app om in te loggen".
struct WidgetStatusLine: View {
    let freshness: WidgetFreshness
    let updatedAt: Date?
    let now: Date

    var body: some View {
        switch freshness {
        case .live:
            EmptyView()
        case .cached:
            label(updatedAt.map { WidgetFormat.updated($0, now: now) } ?? "Geen verbinding", symbol: "wifi.slash")
        case .needsLogin:
            label("Open de app om in te loggen", symbol: "person.crop.circle.badge.exclamationmark")
        }
    }

    private func label(_ text: String, symbol: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// Widget zonder momentopname: uitleg + (bij uitgelogd) "Open de app".
struct WidgetPlaceholderView: View {
    let title: String
    let symbol: String
    let freshness: WidgetFreshness
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(title, systemImage: symbol)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: freshness == .needsLogin ? "person.crop.circle.badge.exclamationmark" : symbol)
                    .font(.title3.weight(.semibold))
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: symbol).font(.headline).widgetAccentable()
                Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.tint)
                    .widgetAccentable()
                Spacer(minLength: 0)
                Text(title).font(.headline)
                Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private var message: String {
        freshness == .needsLogin ? "Open de app om in te loggen." : "Open de app om gegevens te laden."
    }
}

/// Gekleurde cirkel met symbool (in getinte modus alleen het symbool, anders valt het weg).
struct WidgetStatusIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 30
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if renderingMode == .fullColor {
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(color.gradient, in: Circle())
        } else {
            Image(systemName: symbol + ".circle.fill")
                .font(.system(size: size * 0.9, weight: .semibold))
                .frame(width: size, height: size)
                .widgetAccentable()
        }
    }
}

/// Vierkant icoon met afgeronde hoeken (zoals Instellingen).
struct WidgetIconTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 26
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if renderingMode == .fullColor {
            Image(systemName: symbol)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
        } else {
            Image(systemName: symbol)
                .font(.system(size: size * 0.55, weight: .semibold))
                .frame(width: size, height: size)
                .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
                .widgetAccentable()
        }
    }
}

/// Dunne balk (0…1) met kleur, voor schijfgebruik.
struct WidgetBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        Capsule()
            .fill(Color.primary.opacity(0.1))
            .frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { g in
                    Capsule()
                        .fill(color)
                        .frame(width: max(4, g.size.width * min(1, max(0, fraction))))
                        .widgetAccentable()
                }
            }
    }
}
