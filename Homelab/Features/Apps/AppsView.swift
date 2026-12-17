import SwiftUI
import UIKit

/// Apps-tab: alle zelf gehoste apps als tegels per groep, met zoeken.
/// De lijst komt live van de backend (`/static/apps/apps.json`, achter login) en wordt op het
/// toestel bewaard, zodat de tab na de eerste keer direct (en offline) opent.
struct AppsView: View {
    @Environment(APIClient.self) private var api
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    private var store: AppCatalogStore { .shared }
    @State private var query = ""

    private func filtered(_ catalog: AppCatalog) -> [AppGroup] {
        let words = query.normalizedForSearch.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return catalog.groups }
        return catalog.groups.compactMap { group in
            let hits = group.apps.filter { app in
                let key = app.searchKey(group: group.title)
                return words.allSatisfy { key.contains($0) }
            }
            return hits.isEmpty ? nil : AppGroup(title: group.title, apps: hits)
        }
    }

    /// Thuisscherm-raster: 4 kolommen op iPhone, 3 bij grote tekst, adaptief op iPad.
    private var columns: [GridItem] {
        if sizeClass == .regular {
            return [GridItem(.adaptive(minimum: 104, maximum: 140), spacing: 4, alignment: .top)]
        }
        let count = typeSize >= .xxLarge ? 3 : 4
        return Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: count)
    }

    var body: some View {
        NavigationStack {
            LoadableView(store.state, retry: { await store.load(api: api, force: true) }) { catalog in
                grid(catalog)
            }
            .navigationTitle("Apps")
            .searchable(text: $query, prompt: "Zoek een app")
            .accountToolbar()
            .task { await store.load(api: api) }
            .refreshable { await store.load(api: api, force: true) }
        }
    }

    @ViewBuilder private func grid(_ catalog: AppCatalog) -> some View {
        let groups = filtered(catalog)
        List {
            ForEach(groups) { group in
                Section {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(group.apps) { app in
                            AppTile(app: app)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 16, leading: 8, bottom: 14, trailing: 8))
                } header: {
                    Text(group.title)
                } footer: {
                    if group.id == groups.last?.id, groups.contains(where: { $0.apps.contains(where: \.isLAN) }) {
                        HStack(spacing: 6) {
                            LANDot(size: 8, ring: false)
                            Text("Alleen thuis of via VPN")
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if catalog.groups.allSatisfy({ $0.apps.isEmpty }) {
                EmptyStateView("Geen apps", systemImage: "square.grid.2x2",
                               message: "De backend heeft (nog) geen apps in de catalogus.")
            } else if groups.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
    }
}

/// Eén app-tegel in iOS-thuisschermstijl: vast icoonvierkant (continue hoeken), naam op één regel.
private struct AppTile: View {
    let app: AppEntry
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Groeit mee met Dynamic Type, maar begrensd zodat 3-4 tegels naast elkaar blijven passen.
    @ScaledMetric(relativeTo: .caption) private var scaledTile: CGFloat = 60

    private var tileSize: CGFloat { min(scaledTile, sizeClass == .regular ? 76 : 68) }
    private var corner: CGFloat { tileSize * 0.225 }

    var body: some View {
        Button {
            open()
        } label: {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(tileFill)
                    .overlay {
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.07), lineWidth: 0.5)
                    }
                    .overlay { icon.frame(width: tileSize * 0.64, height: tileSize * 0.64) }
                    .frame(width: tileSize, height: tileSize)
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.06), radius: 2, y: 1)
                    .overlay(alignment: .topTrailing) {
                        if app.isLAN {
                            LANDot(size: 12)
                                .offset(x: 4, y: -4)
                        }
                    }
                VStack(spacing: 1) {
                    Text(app.title)
                        .font(.caption)
                        .foregroundStyle(.primary)
                    if let sub = app.sub {
                        Text(sub)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .allowsTightening(true)
                .padding(.horizontal, 2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.title + (app.sub.map { ", \($0)" } ?? ""))
        .accessibilityHint(app.isLAN ? "Alleen thuis of via VPN" : "")
        .accessibilityAddTraits(.isLink)
        .contextMenu {
            Button("Open", systemImage: "safari") { open() }
            Button("Kopieer link", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = app.url
                Haptics.success()
            }
        } preview: {
            VStack(spacing: 10) {
                icon.frame(width: 64, height: 64)
                Text(app.title + (app.sub.map { " (\($0))" } ?? "")).font(.headline)
                Text(app.url).font(.footnote).foregroundStyle(.secondary)
            }
            .padding(24)
        }
    }

    private var tileFill: LinearGradient {
        LinearGradient(colors: colorScheme == .dark
                       ? [Color(white: 0.24), Color(white: 0.18)]
                       : [.white, Color(white: 0.955)],
                       startPoint: .top, endPoint: .bottom)
    }

    private var icon: some View {
        RemoteAppIcon(entry: app)
    }

    private func open() {
        guard let url = app.link else { return }
        Haptics.tap()
        openURL(url)
    }
}

/// Paarse stip = alleen bereikbaar thuis of via VPN. Met ring in de kaartkleur als badge op een tegel.
private struct LANDot: View {
    var size: CGFloat = 12
    var ring = true
    var body: some View {
        Circle()
            .fill(Color.indigo)
            .frame(width: size, height: size)
            .padding(ring ? 2 : 0)
            .background(Circle().fill(ring ? Color(.secondarySystemGroupedBackground) : .clear))
            .accessibilityHidden(true)
    }
}

/// Indrukeffect zoals op het thuisscherm.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
