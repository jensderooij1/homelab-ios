import Foundation

/// Fout uit `APIClient`. `localizedDescription` is Nederlands en direct toonbaar.
enum APIError: LocalizedError {
    /// Niet (meer) ingelogd; de app toont dan automatisch het loginscherm.
    case notAuthenticated
    /// Geen verbinding / time-out / TLS.
    case network(URLError)
    /// Server antwoordde met een niet-2xx status. `detail` = FastAPI `{"detail": ...}` of korte tekst.
    case http(status: Int, detail: String?)
    /// JSON paste niet op het verwachte model.
    case decoding(String)
    case invalidURL(String)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return "Je bent niet (meer) ingelogd."
        case .network(let e):
            switch e.code {
            case .notConnectedToInternet, .networkConnectionLost: return "Geen internetverbinding."
            case .timedOut: return "De server reageert niet (time-out)."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return "Kan de server niet bereiken."
            default: return "Netwerkfout: \(e.localizedDescription)"
            }
        case .http(let status, let detail):
            if let detail, !detail.isEmpty { return detail }
            switch status {
            case 403: return "Geen toegang (403)."
            case 404: return "Niet gevonden (404)."
            case 500...599: return "Serverfout (\(status)). Probeer het later opnieuw."
            default: return "Onverwachte serverreactie (\(status))."
            }
        case .decoding(let msg):
            return "Onverwacht antwoord van de server: \(msg)"
        case .invalidURL(let path):
            return "Ongeldig adres: \(path)"
        }
    }

    /// HTTP-status bij `.http`, anders `nil`.
    var statusCode: Int? {
        if case .http(let s, _) = self { return s }
        return nil
    }

    /// Haalt een leesbare foutmelding uit een foutbody: FastAPI `{"detail": "..."}`,
    /// `{"detail": [{"msg": ...}]}` (validatie), `{"error": "..."}`, of korte platte tekst.
    static func detail(from data: Data) -> String? {
        if let json = try? JSONDecoder().decode(JSONValue.self, from: data) {
            for key in ["detail", "error", "message"] {
                guard let v = json[key] else { continue }
                if let s = v.string { return s }
                if let arr = v.array {
                    let msgs = arr.compactMap { $0["msg"]?.string ?? $0.string }
                    if !msgs.isEmpty { return msgs.joined(separator: "\n") }
                }
            }
            return nil
        }
        guard let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty, text.count < 300, !text.hasPrefix("<") else { return nil }
        return text
    }
}

/// Lege respons (bijv. 204) voor `send`/`perform`.
struct EmptyResponse: Codable, Equatable {}

/// Placeholder-body voor requests zonder body.
struct NoBody: Encodable {}

enum HTTPMethod: String {
    case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE"
}
