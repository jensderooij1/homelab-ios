import SwiftUI
import UIKit

/// Antwoord van `GET /api/me` en `PUT /api/me/avatar`.
struct MeResponse: Decodable {
    var username: String?
    var avatarURL: String?

    enum CodingKeys: String, CodingKey {
        case username
        case avatarURL = "avatar_url"
    }
}

/// Profiel van de ingelogde gebruiker (profielfoto). Eén bron voor de avatar in de toolbar,
/// Instellingen en de Gebruikers-tab.
///
/// Endpoints: `GET /api/me`, `PUT /api/me/avatar` (ruwe JPEG), `DELETE /api/me/avatar`.
@Observable @MainActor
final class ProfileStore {
    static let shared = ProfileStore()

    /// Pad van de profielfoto (`/api/avatars/<naam>?v=…`), of `nil` (initialen).
    private(set) var avatarURL: String?
    /// `true` zodra `/api/me` één keer is gelezen (of de foto net is gewijzigd).
    private(set) var loaded = false

    func load(_ api: APIClient) async {
        guard let me: MeResponse = try? await api.get("/api/me") else { return }
        avatarURL = me.avatarURL
        loaded = true
    }

    /// Verkleint tot een vierkante JPEG van 512×512 en uploadt hem.
    func upload(_ image: UIImage, username: String, api: APIClient) async throws {
        guard let jpeg = AvatarImages.squareJPEG(image) else {
            throw APIError.decoding("Kon de foto niet verwerken")
        }
        let (data, _) = try await api.fetch(.put, "/api/me/avatar", body: jpeg, contentType: "image/jpeg")
        // Backend geeft het nieuwe pad terug; anders (demomodus) zelf een versie maken.
        let path = (try? JSONDecoder().decode(MeResponse.self, from: data))?.avatarURL
            ?? "/api/avatars/\(username)?v=\(Int(Date().timeIntervalSince1970))"
        AvatarImages.store(jpeg, for: path)
        avatarURL = path
        loaded = true
    }

    func remove(_ api: APIClient) async throws {
        try await api.perform(.delete, "/api/me/avatar")
        avatarURL = nil
        loaded = true
    }

    func reset() {
        avatarURL = nil
        loaded = false
    }
}

/// Profielfoto's: in het geheugen en op schijf (`RemoteCache`, sleutel = pad incl. `?v=`),
/// opgehaald met de gewone tokens.
@MainActor
enum AvatarImages {
    private static var memory: [String: UIImage] = [:]
    private static var inflight: [String: Task<UIImage?, Never>] = [:]

    static func cached(_ path: String) -> UIImage? {
        if let m = memory[path] { return m }
        guard let data = RemoteCache.read(path), let img = UIImage(data: data) else { return nil }
        memory[path] = img
        return img
    }

    static func store(_ data: Data, for path: String) {
        RemoteCache.write(data, for: path)
        memory[path] = UIImage(data: data)
    }

    static func load(_ path: String, api: APIClient) async -> UIImage? {
        if let c = cached(path) { return c }
        if let t = inflight[path] { return await t.value }
        let task = Task { () -> UIImage? in
            guard let r = try? await api.fetch(.get, path), let img = UIImage(data: r.0) else { return nil }
            RemoteCache.write(r.0, for: path)
            return img
        }
        inflight[path] = task
        let img = await task.value
        inflight[path] = nil
        if let img { memory[path] = img }
        return img
    }

    /// Midden uitsnijden tot een vierkant, verkleinen tot `side`×`side` en als JPEG coderen.
    nonisolated static func squareJPEG(_ image: UIImage, side: CGFloat = 512, quality: CGFloat = 0.8) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = side / min(size.width, size.height)
        let drawn = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let square = renderer.image { _ in
            image.draw(in: CGRect(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2,
                                  width: drawn.width, height: drawn.height))
        }
        return square.jpegData(compressionQuality: quality)
    }
}
