import Foundation

/// Soepel datums lezen uit backend-JSON. Geen globale decoder-strategie: gebruik deze helpers
/// in je eigen `init(from:)` of via `JSONDecoder.lenientDates()`.
///
/// Ondersteunt: ISO 8601 met/zonder fractie en met/zonder tijdzone (Python `isoformat()`,
/// ook 6 cijfers achter de komma), sqlite `"YYYY-MM-DD HH:MM:SS"`, `"YYYY-MM-DD"` en
/// Unix-tijd (seconden of milliseconden). Datums zonder tijdzone worden als UTC gelezen.
enum DateParsing {
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let iso = ISO8601DateFormatter()

    private static let naive: [DateFormatter] = [
        "yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss.SSS",
        "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd",
    ].map { fmt in
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = fmt
        return f
    }

    /// Parseert een datumstring; `nil` als geen enkel formaat past.
    static func parse(_ raw: String) -> Date? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return nil }
        // fracties langer dan 3 cijfers (Python: microseconden) afkappen tot milliseconden
        if let r = s.range(of: #"\.(\d{3})\d+"#, options: .regularExpression) {
            let digits = s[r].prefix(4)
            s.replaceSubrange(r, with: digits)
        }
        if s.hasSuffix("z") { s = String(s.dropLast()) + "Z" }
        if let d = isoFrac.date(from: s) ?? iso.date(from: s) { return d }
        for f in naive { if let d = f.date(from: s) { return d } }
        if let n = Double(s) { return date(fromEpoch: n) }
        return nil
    }

    /// Unix-tijd in seconden of (als > 1e11) milliseconden.
    static func date(fromEpoch n: Double) -> Date {
        Date(timeIntervalSince1970: n > 1e11 ? n / 1000 : n)
    }
}

extension KeyedDecodingContainer {
    /// Leest een datum als string (zie `DateParsing`) of als Unix-getal.
    func decodeDate(forKey key: Key) throws -> Date {
        if let n = try? decode(Double.self, forKey: key) { return DateParsing.date(fromEpoch: n) }
        let s = try decode(String.self, forKey: key)
        guard let d = DateParsing.parse(s) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "Onbekend datumformaat: \(s)")
        }
        return d
    }

    /// Als `decodeDate`, maar `nil` bij ontbrekend, null, leeg of onleesbaar.
    func decodeDateIfPresent(forKey key: Key) throws -> Date? {
        guard contains(key), !((try? decodeNil(forKey: key)) ?? true) else { return nil }
        if let n = try? decode(Double.self, forKey: key) { return DateParsing.date(fromEpoch: n) }
        guard let s = try? decode(String.self, forKey: key) else { return nil }
        return DateParsing.parse(s)
    }
}

extension JSONDecoder {
    /// Opt-in decoder die alle `Date`-velden soepel leest (zie `DateParsing`).
    static func lenientDates() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            if let n = try? c.decode(Double.self) { return DateParsing.date(fromEpoch: n) }
            let s = try c.decode(String.self)
            guard let date = DateParsing.parse(s) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Onbekend datumformaat: \(s)")
            }
            return date
        }
        return d
    }
}
