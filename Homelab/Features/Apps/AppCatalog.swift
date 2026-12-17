import Foundation
import Observation
import SwiftUI
import UIKit

/// Model of `/static/apps/apps.json` (same file as the web version).
struct AppCatalog: Decodable {
    var groups: [AppGroup]
}

struct AppGroup: Decodable, Identifiable {
    var title: String
    var apps: [AppEntry]
    var id: String { title }
}

struct AppEntry: Decodable, Identifiable, Hashable {
    var title: String
    var sub: String?
    var url: String
    /// File name in `/static/apps/icons/`.
    var icon: String
    /// Different file in dark mode.
    var iconDark: String?
    /// Lighten a dark logo in dark mode.
    var invertDark: Bool?
    /// Only reachable on the local network / VPN.
    var lan: Bool?

    var id: String { url + title + (sub ?? "") }
    var link: URL? { URL(string: url) }
    var isLAN: Bool { lan == true }

    func iconFile(dark: Bool) -> String { dark ? (iconDark ?? icon) : icon }

    /// Search key like the web version: title, sub, group and URL without scheme, without accents.
    func searchKey(group: String) -> String {
        let bare = url.replacingOccurrences(of: #"^https?://"#, with: "", options: .regularExpression)
        return [title, sub ?? "", group, bare].joined(separator: " ").normalizedForSearch
    }
}

extension String {
    /// Kleine letters, zonder accenten (voor zoeken).
    var normalizedForSearch: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "nl_NL")).lowercased()
    }

    /// Only letters and digits, lowercase (for matching names between APIs).
    var matchKey: String {
        normalizedForSearch.filter { $0.isLetter || $0.isNumber }
    }
}

/// The app catalogue, loaded live from the backend (behind login) and cached on device so the
/// Apps tab opens instantly and works offline after the first load. Shared with other tabs that
/// need app icons (Gebruikers).
@Observable
@MainActor
final class AppCatalogStore {
    static let shared = AppCatalogStore()
    static let path = "/static/apps/apps.json"

    private(set) var state: Loadable<AppCatalog> = .idle
    @ObservationIgnored private var refreshedThisSession = false

    init() {
        if let data = RemoteCache.read(Self.path), let cached = try? JSONDecoder().decode(AppCatalog.self, from: data) {
            state = .loaded(cached)
        }
    }

    var catalog: AppCatalog? { state.value }

    /// Fetches the catalogue. Without `force` only once per app session (the cached copy is shown meanwhile).
    func load(api: APIClient, force: Bool = false) async {
        if refreshedThisSession && !force && state.value != nil { return }
        state.beginLoading()
        do {
            let (data, _) = try await api.fetch(.get, Self.path)
            let live = try JSONDecoder().decode(AppCatalog.self, from: data)
            RemoteCache.write(data, for: Self.path)
            state = .loaded(live)
            refreshedThisSession = true
        } catch {
            state.fail(error)
        }
    }

    /// Finds the catalogue entry for an app known elsewhere (e.g. an SSO application):
    /// first by host of `url`, then by name (exact, then the longest catalogue title the name starts with).
    func entry(url: String? = nil, name: String? = nil, slug: String? = nil) -> AppEntry? {
        guard let groups = catalog?.groups else { return nil }
        let all = groups.flatMap(\.apps)
        if let host = url.flatMap({ URL(string: $0)?.host?.lowercased() }), !host.isEmpty,
           let hit = all.first(where: { URL(string: $0.url)?.host?.lowercased() == host }) {
            return hit
        }
        for candidate in [name, slug].compactMap({ $0?.matchKey }).filter({ !$0.isEmpty }) {
            if let hit = all.first(where: { ($0.title + ($0.sub ?? "")).matchKey == candidate }) { return hit }
            if let hit = all.first(where: { $0.title.matchKey == candidate }) { return hit }
            if let hit = all.filter({ !$0.title.matchKey.isEmpty && candidate.hasPrefix($0.title.matchKey) })
                .max(by: { $0.title.count < $1.title.count }) {
                return hit
            }
        }
        return nil
    }
}

// MARK: - Icons

/// Loads app icons from `/static/apps/icons/`. iOS can't draw SVG, so for `x.svg` the raster
/// rendition `x.png` next to it is requested. Memory + disk cache; refreshed once per session.
@MainActor
final class AppIconLoader {
    static let shared = AppIconLoader()
    private let memory = NSCache<NSString, UIImage>()
    private var revalidated: Set<String> = []
    private var inflight: [String: Task<UIImage?, Never>] = [:]

    nonisolated static func path(for file: String) -> String {
        let ns = file as NSString
        let name = ns.pathExtension.lowercased() == "svg" ? ns.deletingPathExtension + ".png" : file
        return "/static/apps/icons/" + (name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)
    }

    /// Synchronous: memory or disk cache (for the first frame, no flicker).
    func cached(_ file: String) -> UIImage? {
        if let img = memory.object(forKey: file as NSString) { return img }
        guard let data = RemoteCache.read(Self.path(for: file)), let img = UIImage(data: data) else { return nil }
        memory.setObject(img, forKey: file as NSString)
        return img
    }

    func image(_ file: String, api: APIClient) async -> UIImage? {
        let cachedImage = cached(file)
        if cachedImage != nil && revalidated.contains(file) { return cachedImage }
        if let running = inflight[file] { return await running.value ?? cachedImage }
        let path = Self.path(for: file)
        let task = Task<UIImage?, Never> { @MainActor in
            guard let result = try? await api.fetch(.get, path), let img = UIImage(data: result.0) else { return nil }
            RemoteCache.write(result.0, for: path)
            self.memory.setObject(img, forKey: file as NSString)
            return img
        }
        inflight[file] = task
        let fresh = await task.value
        inflight[file] = nil
        revalidated.insert(file)
        return fresh ?? cachedImage
    }
}

/// App icon from the backend, with a placeholder while loading or when there is none.
struct RemoteAppIcon: View {
    let entry: AppEntry?
    /// Letter shown when there is no icon (usually the first letter of the name).
    var fallbackLetter: String? = nil
    @Environment(APIClient.self) private var api
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?
    @State private var loadedFile: String?

    private var file: String? { entry?.iconFile(dark: colorScheme == .dark) }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .modifier(InvertInDark(active: entry?.invertDark == true && colorScheme == .dark))
            } else if let fallbackLetter {
                Text(fallbackLetter)
                    .font(.headline)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "app.dashed")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .fontWeight(.light)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: file) {
            guard let file else { image = nil; return }
            if loadedFile != file { image = AppIconLoader.shared.cached(file) }
            loadedFile = file
            if let fresh = await AppIconLoader.shared.image(file, api: api) { image = fresh }
        }
    }
}

/// Donker logo lichter maken in donkere modus (zoals `filter: invert(1) hue-rotate(180deg)` op het web).
struct InvertInDark: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        if active {
            content.colorInvert().hueRotation(.degrees(180)).brightness(0.03)
        } else {
            content
        }
    }
}
