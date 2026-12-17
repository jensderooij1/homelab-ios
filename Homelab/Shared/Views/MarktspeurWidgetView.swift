import SwiftUI
import UIKit
import WidgetKit

/// Inhoud van de Marktspeur-widget. De widget zet `contentMarginsDisabled()`: de foto in de kleine
/// widget loopt door tot de rand; marges regelt deze view zelf.
struct MarktspeurWidgetView: View {
    let search: MarktspeurSnapshot.Search?
    let images: [String: UIImage]
    let freshness: WidgetFreshness
    let updatedAt: Date?
    let family: WidgetFamily
    let now: Date

    var body: some View {
        if let search, !search.items.isEmpty {
            switch family {
            case .systemMedium: medium(search)
            default: small(search, item: search.items[0])
            }
        } else {
            WidgetPlaceholderView(title: search?.name ?? "Marktspeur", symbol: "tag", freshness: freshness, family: family)
                .padding(16)
                .widgetURL(search.flatMap { WidgetLinks.search($0.id) } ?? WidgetLinks.marktspeur)
        }
    }

    // MARK: Klein: foto bovenaan, prijs, titel, oordeel

    private func small(_ search: MarktspeurSnapshot.Search, item: MarktspeurSnapshot.Item) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            photo(item)
                .frame(height: 78)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(alignment: .topLeading) {
                    if item.isNew { badge("Nieuw", color: .green).padding(8) }
                }
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(WidgetFormat.price(cents: item.priceCents, type: item.priceType))
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .privacySensitive()
                    Spacer(minLength: 2)
                    if let score = item.score { scoreView(score) }
                }
                Text(item.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                if freshness == .live {
                    Text(item.verdict ?? search.name)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    WidgetStatusLine(freshness: freshness, updatedAt: updatedAt, now: now)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 7)
            Spacer(minLength: 0)
        }
        .widgetURL(WidgetLinks.search(search.id))
    }

    // MARK: Middel: top 3 naast elkaar

    private func medium(_ search: MarktspeurSnapshot.Search) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "tag.fill")
                    .foregroundStyle(.orange)
                    .widgetAccentable()
                Text(search.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if freshness != .live {
                    WidgetStatusLine(freshness: freshness, updatedAt: updatedAt, now: now)
                        .fixedSize()
                } else if search.newInTop > 0 {
                    badge("\(search.newInTop) nieuw", color: .green)
                } else if let next = search.nextRun {
                    Text(WidgetFormat.when(next, now: now))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .top, spacing: 10) {
                ForEach(0..<3, id: \.self) { i in
                    if i < search.items.count {
                        column(search.items[i], rank: i + 1)
                    } else {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .widgetURL(WidgetLinks.search(search.id))
    }

    private func column(_ item: MarktspeurSnapshot.Item, rank: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            photo(item)
                .frame(height: 66)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .topLeading) {
                    Text("\(rank)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(.black.opacity(0.55), in: Circle())
                        .padding(5)
                }
            Text(WidgetFormat.price(cents: item.priceCents, type: item.priceType))
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .privacySensitive()
            Text(item.title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Onderdelen

    @ViewBuilder
    private func photo(_ item: MarktspeurSnapshot.Item) -> some View {
        if let url = item.imageURL, let image = images[url] {
            Color.clear.overlay {
                Image(uiImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.accentedDesaturated)
                    .aspectRatio(contentMode: .fill)
            }
        } else {
            LinearGradient(colors: [.orange.opacity(0.35), .orange.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay {
                    Image(systemName: "photo")
                        .font(.title3)
                        .foregroundStyle(.orange.opacity(0.8))
                }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.gradient, in: Capsule())
            .widgetAccentable()
    }

    private func scoreView(_ score: Int) -> some View {
        Text("\(score)")
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(score >= 70 ? .green : score >= 50 ? .orange : Color.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.fill.tertiary, in: Capsule())
            .accessibilityLabel("Score \(score)")
    }
}
