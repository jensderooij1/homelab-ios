import CryptoKit
import Foundation
import UIKit

/// Deep links vanuit de widgets (zie `AppRouter.handleOpenURL`).
enum WidgetLinks {
    private static func url(_ path: String) -> URL? { URL(string: "\(AppConfig.urlScheme)://\(path)") }

    static var servers: URL? { url("servers") }
    static func host(_ name: String) -> URL? {
        url("servers/host/" + (name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name))
    }
    static var marktspeur: URL? { url("marktspeur") }
    static func search(_ id: Int) -> URL? { url("marktspeur/search/\(id)") }
    static var actual: URL? { url("actual") }
    static func upload(_ id: Int) -> URL? { url("actual/upload/\(id)") }
}

/// Korte Nederlandse opmaak voor widgets (tijdzone van het toestel).
enum WidgetFormat {
    private static let nl = Locale(identifier: "nl_NL")

    private static func hhmm(_ d: Date) -> String {
        d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(nl))
    }

    /// "vandaag 14:05", "gisteren 03:12", "morgen 07:30", "zo 03:00" (binnen een week), anders "15 dec".
    static func when(_ date: Date?, now: Date) -> String {
        guard let date else { return "—" }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day ?? 0
        switch days {
        case 0: return "vandaag \(hhmm(date))"
        case -1: return "gisteren \(hhmm(date))"
        case 1: return "morgen \(hhmm(date))"
        case -6...6: return date.formatted(.dateTime.weekday(.abbreviated).locale(nl)) + " " + hhmm(date)
        default: return date.formatted(.dateTime.day().month(.abbreviated).locale(nl))
        }
    }

    /// "bijgewerkt 12 min geleden".
    static func updated(_ date: Date, now: Date) -> String {
        "bijgewerkt " + date.relativeDutch(now: max(now, date))
    }

    static let priceTypes = [
        "MIN_BID": "bieden vanaf", "FAST_BID": "bieden", "NEGOTIABLE": "t.e.a.b.",
        "SEE_DESCRIPTION": "zie omschrijving", "FREE": "gratis", "NOTK": "n.o.t.k.",
        "RESERVED": "gereserveerd", "EXCHANGE": "ruilen", "ON_REQUEST": "op aanvraag",
    ]

    /// "€ 250", of de prijsvorm ("Bieden", "Gratis") als er geen bedrag is.
    static func price(cents: Int?, type: String?) -> String {
        if let cents, cents > 0 {
            return "€ " + (Double(cents) / 100).formatted(.number.precision(.fractionLength(0)).locale(nl))
        }
        let t = type.flatMap { priceTypes[$0] } ?? ""
        return t.isEmpty ? "Bieden" : t.prefix(1).uppercased() + t.dropFirst()
    }
}

/// Advertentiefoto's voor widgets (die geen AsyncImage kunnen gebruiken): downloaden, verkleinen
/// en als JPEG bewaren in de gedeelde map. Oude bestanden (> 7 dagen) worden opgeruimd.
enum WidgetImages {
    private static var dir: URL {
        let d = SharedEnvironment.sharedDirectory.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private static func file(_ url: String) -> URL {
        let hash = SHA256.hash(data: Data(url.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent("\(hash).jpg")
    }

    static func load(_ urls: [String], maxPixels: CGFloat = 360) async -> [String: UIImage] {
        prune()
        var out: [String: UIImage] = [:]
        await withTaskGroup(of: (String, UIImage?).self) { group in
            for url in Set(urls) {
                group.addTask { (url, await WidgetImages.image(url, maxPixels: maxPixels)) }
            }
            for await (url, image) in group {
                if let image { out[url] = image }
            }
        }
        return out
    }

    private static func image(_ url: String, maxPixels: CGFloat) async -> UIImage? {
        let path = file(url)
        if let cached = UIImage(contentsOfFile: path.path) { return cached }
        guard let remote = URL(string: url), remote.scheme == "https" else { return nil }
        var req = URLRequest(url: remote)
        req.timeoutInterval = 10
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let full = UIImage(data: data) else { return nil }
        let scale = min(1, maxPixels / max(full.size.width, full.size.height, 1))
        let size = CGSize(width: (full.size.width * scale).rounded(), height: (full.size.height * scale).rounded())
        let small = full.preparingThumbnail(of: size) ?? full
        if let jpeg = small.jpegData(compressionQuality: 0.8) { try? jpeg.write(to: path, options: .atomic) }
        return small
    }

    private static func prune() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        for f in files {
            let date = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if date < cutoff { try? fm.removeItem(at: f) }
        }
    }
}
