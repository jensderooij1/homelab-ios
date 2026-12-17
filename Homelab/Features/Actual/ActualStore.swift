import Foundation
import Observation

/// Toestand van de Actual-tab: recente uploads (met polling), lopende upload met voortgang,
/// bankkeuze bij twijfel, correcties van Claude-categorieën en korte meldingen.
@Observable
@MainActor
final class ActualStore {
    var uploads: Loadable<[ActualUpload]> = .idle
    /// Aantal zichtbare uploads in de lijst (5, "Bekijk meer" +10; de API geeft er max 40).
    var shown = 5

    /// Lopende upload: naam + voortgang (0…1). Bij 1 = "verwerken…".
    var uploading: (name: String, progress: Double)?
    /// Bestand waarvoor de fleet-API de bank niet herkende; toont de bankkeuze.
    var needBank: ActualFile?
    /// Bestanden die na de bankkeuze nog geüpload moeten worden.
    private var queueAfterChoice: [ActualFile] = []

    /// Transacties waarvan de categorie nu wordt aangepast.
    var recategorizing: Set<String> = []

    var toast: ActualToast?

    var isBusy: Bool { uploads.value?.contains(where: { $0.status.isBusy }) ?? false }

    func upload(id: Int) -> ActualUpload? { uploads.value?.first { $0.id == id } }

    // MARK: - Laden + polling

    func load(api: APIClient) async {
        uploads.beginLoading()
        do {
            let (raw, _) = try await api.fetch(.get, "/api/fleet/uploads")
            let resp: ActualUploadsResponse
            do { resp = try JSONDecoder().decode(ActualUploadsResponse.self, from: raw) }
            catch { throw APIError.decoding(error.localizedDescription) }
            WidgetBridge.actual(uploads: raw)
            let before = Dictionary((uploads.value ?? []).map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
            uploads = .loaded(resp.uploads)
            // Net klaar → melding (zoals het web)
            for u in resp.uploads {
                guard let was = before[u.id], was != u.status, u.status.isFinished else { continue }
                if u.status == .ok {
                    Haptics.success()
                    show("\(u.filename): \(u.summary)", kind: .ok)
                } else {
                    Haptics.warning()
                    show("\(u.filename): \(u.status.label.lowercased())", kind: .warn)
                }
            }
        } catch {
            uploads.fail(error)
        }
    }

    /// Pollt zolang de view zichtbaar is: elke 3 s als er iets bezig is, anders elke 30 s.
    func pollLoop(api: APIClient) async {
        while !Task.isCancelled {
            await load(api: api)
            let delay: Duration = isBusy ? .seconds(3) : .seconds(30)
            try? await Task.sleep(for: delay)
        }
    }

    // MARK: - Uploaden

    func upload(_ files: [ActualFile], api: APIClient, auth: AuthManager) async {
        var rest = files
        while !rest.isEmpty {
            let file = rest.removeFirst()
            if file.data.count > ActualFile.maxSize {
                Haptics.error()
                show("\(file.name) is groter dan 20 MB", kind: .fail)
                continue
            }
            if file.data.isEmpty {
                show("\(file.name) is leeg", kind: .fail)
                continue
            }
            uploading = (file.name, 0)
            do {
                let reply = try await ActualUploader.send(file, api: api, auth: auth) { [weak self] p in
                    self?.uploading?.progress = p
                }
                if reply.needBank {
                    uploading = nil
                    queueAfterChoice = rest
                    needBank = file
                    return
                }
                Haptics.success()
                if let dup = reply.duplicateOf {
                    show("Al eens geüpload op \(ActualFormat.when(Date(timeIntervalSince1970: dup))); dubbele transacties slaat Actual over", kind: .info)
                } else {
                    show("\(file.name) → \(reply.bank ?? "Actual")", kind: .ok)
                }
            } catch is CancellationError {
                break
            } catch {
                Haptics.error()
                show("\(file.name): \(error.localizedDescription)", kind: .fail)
            }
        }
        uploading = nil
        await load(api: api)
    }

    /// Bankkeuze na `need_bank` (synchroon, zodat de sheet meteen dicht kan): geeft de bestanden
    /// terug die nu geüpload moeten worden. Met bank: hetzelfde bestand opnieuw met `X-Bank`;
    /// zonder (geannuleerd): alleen de rest van de wachtrij.
    func takeBankChoice(_ bank: ActualBank?) -> [ActualFile] {
        guard var file = needBank else { return [] }
        needBank = nil
        let rest = queueAfterChoice
        queueAfterChoice = []
        guard let bank else { return rest }
        file.bank = bank
        return [file] + rest
    }

    // MARK: - Categorie corrigeren

    func recategorize(uploadID: Int, item: ActualAIItem, to category: String, api: APIClient) async {
        guard category != item.category, !recategorizing.contains(item.id) else { return }
        recategorizing.insert(item.id)
        defer { recategorizing.remove(item.id) }
        do {
            let body = try JSONEncoder().encode(ActualRecategorizeBody(txid: item.id, category: category))
            let (data, _) = try await api.fetch(.post, "/api/fleet/uploads/\(uploadID)/recategorize", body: body,
                                                contentType: "application/json",
                                                headers: ["X-Requested-With": AppConfig.fleetCSRF])
            let reply = try? JSONDecoder().decode(ActualRecategorizeReply.self, from: data)
            updateItem(uploadID: uploadID, txid: item.id) { $0.category = category; $0.corrected = true }
            Haptics.success()
            if let m = reply?.merchant, !m.isEmpty {
                show("Aangepast. Voortaan is “\(m)” \(category)", kind: .ok)
            } else {
                show("Aangepast naar \(category)", kind: .ok)
            }
        } catch is CancellationError {
        } catch {
            Haptics.error()
            show("Aanpassen mislukt: \(error.localizedDescription)", kind: .fail)
            await load(api: api)
        }
    }

    private func updateItem(uploadID: Int, txid: String, _ change: (inout ActualAIItem) -> Void) {
        guard var list = uploads.value,
              let u = list.firstIndex(where: { $0.id == uploadID }),
              let t = list[u].ai?.items.firstIndex(where: { $0.id == txid }) else { return }
        change(&list[u].ai!.items[t])
        uploads = .loaded(list)
    }

    // MARK: - Meldingen

    func show(_ text: String, kind: StatusKind) {
        toast = ActualToast(text: text, kind: kind)
    }
}

struct ActualToast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let kind: StatusKind
}

// MARK: - Upload met voortgang

/// `POST /api/fleet/upload` met het bestand als ruwe body (zoals de webversie: geen multipart),
/// naam in `X-Filename` (URL-gecodeerd), optioneel `X-Bank`, en `X-Requested-With: <AppConfig.fleetCSRF>`
/// (CSRF-eis van de fleet-API; de backend-proxy geeft die header door).
///
/// Gebruikt een eigen `URLSession`-uploadtaak voor voortgang; bij een verlopen token valt hij
/// terug op `APIClient.fetch` (die ververst en opnieuw probeert).
@MainActor
enum ActualUploader {
    static func send(_ file: ActualFile, api: APIClient, auth: AuthManager,
                     progress: @escaping @MainActor (Double) -> Void) async throws -> ActualUploadReply {
        var headers = [
            "X-Requested-With": AppConfig.fleetCSRF,
            "X-Filename": ActualFormat.uriComponent(file.name),
        ]
        if let bank = file.bank { headers["X-Bank"] = bank.id }
        let contentType = "application/octet-stream"
        let path = "/api/fleet/upload"

        guard let url = URL(string: path, relativeTo: api.baseURL)?.absoluteURL else { throw APIError.invalidURL(path) }
        var req = URLRequest(url: url, timeoutInterval: 180)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let token = try await auth.validAccessToken()
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let delegate = ActualUploadDelegate { sent, total in
            guard total > 0 else { return }
            let p = min(1, Double(sent) / Double(total))
            Task { @MainActor in progress(p) }
        }
        let data: Data
        let http: HTTPURLResponse
        do {
            let (d, resp) = try await ActualUploadDelegate.session.upload(for: req, from: file.data, delegate: delegate)
            guard let h = resp as? HTTPURLResponse else { throw APIError.network(URLError(.badServerResponse)) }
            data = d
            http = h
        } catch let e as URLError {
            if e.code == .cancelled { throw CancellationError() }
            throw APIError.network(e)
        }
        progress(1)

        if APIClient.isAuthFailure(http) {
            // Token verlopen: APIClient ververst en probeert opnieuw (zonder voortgang).
            let (d, _) = try await api.fetch(.post, path, body: file.data, contentType: contentType, headers: headers)
            return try decodeReply(d)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.http(status: http.statusCode, detail: APIError.detail(from: data))
        }
        return try decodeReply(data)
    }

    private static func decodeReply(_ data: Data) throws -> ActualUploadReply {
        do { return try JSONDecoder().decode(ActualUploadReply.self, from: data) }
        catch { throw APIError.decoding("antwoord op upload") }
    }
}

/// Taakdelegate: voortgang doorgeven en geen redirects volgen (SSO-redirect = 302 zichtbaar).
private final class ActualUploadDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 180
        return URLSession(configuration: config)
    }()

    private let onProgress: @Sendable (Int64, Int64) -> Void

    init(onProgress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        onProgress(totalBytesSent, totalBytesExpectedToSend)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}
