import SwiftUI

/// Gedeelde toestand van de Gebruikers-tab: lijst, detail-cache, navigatie, link-resultaat en meldingen.
@Observable @MainActor
final class GBStore {
    var list: Loadable<GBUsersResponse> = .idle
    var details: [Int: GBUser] = [:]
    var path: [Int] = []
    var linkResult: GBLinkPresentation?
    var toast: String?
    private var toastTask: Task<Void, Never>?
    private var loading = false

    var accessOptions: [GBAccessOption] { list.value?.access ?? [] }
    var mail: GBMailState { list.value?.mail ?? GBMailState() }

    /// Beste beschikbare versie van een gebruiker (detail als die er is, anders uit de lijst).
    func user(_ pk: Int) -> GBUser? {
        details[pk] ?? list.value?.users.first { $0.pk == pk }
    }

    func load(_ api: APIClient) async {
        if loading { return }
        loading = true
        defer { loading = false }
        list.beginLoading()
        do { list = .loaded(try await api.get("/api/users")) }
        catch { list.fail(error) }
    }

    func loadDetail(_ pk: Int, _ api: APIClient) async throws {
        let u: GBUser = try await api.get("/api/users/\(pk)")
        details[pk] = u
    }

    func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation { self?.toast = nil }
        }
    }

    func updateMail(_ m: GBMailState) {
        guard case .loaded(var r) = list else { return }
        r.mail = m
        list = .loaded(r)
    }

    // MARK: acties

    @discardableResult
    func patch(_ pk: Int, _ body: GBPatchBody, ok: String?, api: APIClient) async -> Bool {
        do {
            let u: GBUser = try await api.send(.patch, "/api/users/\(pk)", body: body)
            details[pk] = u
            if let ok { show(ok) }
            Haptics.success()
            Task { await load(api) }
            return true
        } catch is CancellationError {
            return false
        } catch {
            Haptics.error()
            show(error.localizedDescription)
            return false
        }
    }

    /// Label van de eerste toegang met een eigen account (zelfde volgorde als de backend).
    func mainAppName(access: Set<String>) -> String? {
        let own = accessOptions.filter { $0.cat == "own" && access.contains($0.key) }
        return (own.first { !$0.isAdminVariant } ?? own.first)?.label
    }

    func sendLink(_ pk: Int, kind: String, mail: Bool, api: APIClient) async {
        do {
            let r: GBLinkResult = try await api.send(.post, "/api/users/\(pk)/link", body: GBLinkBody(kind: kind, mail: mail))
            let name = user(pk)?.name ?? ""
            Haptics.success()
            linkResult = GBLinkPresentation(pk: pk, name: name, kind: kind, result: r,
                                            appName: user(pk).flatMap { mainAppName(access: Set($0.access)) })
            try? await loadDetail(pk, api)
            await load(api)
        } catch is CancellationError {
        } catch {
            Haptics.error()
            show(error.localizedDescription)
        }
    }

    func delete(_ pk: Int, api: APIClient) async -> Bool {
        do {
            try await api.perform(.delete, "/api/users/\(pk)")
            details[pk] = nil
            path.removeAll { $0 == pk }
            Haptics.success()
            show("Account verwijderd")
            await load(api)
            return true
        } catch is CancellationError {
            return false
        } catch {
            Haptics.error()
            show(error.localizedDescription)
            return false
        }
    }
}

// MARK: - presentatiehulpjes (zelfde teksten als users.js)

extension GBUser {
    var statusBadge: (text: String, kind: StatusKind) {
        switch status {
        case "active": return ("Actief", .ok)
        case "admin": return ("Beheerder", .info)
        case "disabled": return ("Uitgezet", .neutral)
        case "never": return ("Nooit ingelogd", .warn)
        case "invited": return (invite?.valid == true ? "Uitgenodigd" : "Geen wachtwoord", .warn)
        default: return (status, .neutral)
        }
    }

    func accessSummary(_ opts: [GBAccessOption]) -> String {
        if isSuperuser { return "Alle apps" }
        let a = opts.filter { access.contains($0.key) && !$0.isAdminVariant }.map(\.label)
        if a.isEmpty { return "Geen apps" }
        if a.count > 3 { return a.prefix(2).joined(separator: ", ") + " +\(a.count - 2)" }
        return a.joined(separator: ", ")
    }

    var loginSummary: String {
        if let l = lastLogin { return "ingelogd \(l.relativeDutch())" }
        if status == "invited", let inv = invite, inv.valid, let at = inv.at { return "uitgenodigd \(at.relativeDutch())" }
        return "nooit ingelogd"
    }

    /// Nog nooit ingelogd = uitnodiging (welkomstmail), anders een gewone wachtwoord-reset.
    var linkKind: String { lastLogin == nil ? "invite" : "reset" }

    /// Koppelstatus van een eigen app-account (`linked` / `pending`). De backend stuurt die mee in een
    /// veld met dezelfde naam als de toegangsoptie.
    func linkState(_ key: String) -> String? {
        guard let v = raw[key]?.string, v == "linked" || v == "pending" else { return nil }
        return v
    }

    /// Waarde van een extra veld (`GBAccessOption.needs`), `nil` als leeg.
    func extraValue(_ field: String?) -> String? {
        guard let field, !field.isEmpty, let v = raw[field]?.string, !v.isEmpty else { return nil }
        return v
    }

    /// Eerste app waarvan het account nog wordt aangemaakt bij de eerste login.
    func pendingOption(_ opts: [GBAccessOption]) -> GBAccessOption? {
        opts.first { !$0.isAdminVariant && linkState($0.key) == "pending" }
    }

    func accountText(_ app: GBApp, options: [GBAccessOption]) -> String {
        let opt = options.first { $0.slug == app.slug && !$0.isAdminVariant } ?? options.first { $0.slug == app.slug }
        if let opt {
            switch linkState(opt.key) {
            case "pending": return "\(opt.label)-account wordt aangemaakt bij de eerste keer inloggen"
            case "linked": return "Gekoppeld aan een eigen \(opt.label)-account"
            default: break
            }
            if let v = extraValue(opt.needs) { return "Als \(opt.label)-gebruiker “\(v)”" }
        }
        return "Met \(AppConfig.ssoName)-login “\(username)”"
    }

    func matches(_ query: String) -> Bool {
        let q = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return true }
        return [name, username, email].contains {
            $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(q)
        }
    }
}

enum GBCategory: String, CaseIterable, Identifiable {
    case own, data, admin
    var id: String { rawValue }
    var title: String {
        switch self {
        case .own: "Eigen account"
        case .data: "Deelt jouw gegevens"
        case .admin: "Beheertools"
        }
    }
    var note: String? {
        switch self {
        case .own: nil
        case .data: "Diegene ziet hier jouw gegevens, niet die van zichzelf."
        case .admin: "Deze apps hebben achter \(AppConfig.ssoName) geen eigen login meer: wie erin kan, kan alles (instellingen, downloads, servers). Alleen voor mensen die je volledig vertrouwt."
        }
    }
}

extension Date {
    /// "16 dec 2026" (zoals `day()` in users.js).
    var gbDay: String { shortDutch(includeYear: true) }
}

enum GBFormat {
    /// Deze gebruiker in de beheeromgeving van de SSO-provider.
    static func adminURL(pk: Int) -> URL? {
        URL(string: AppConfig.authBaseURL.absoluteString + "/if/admin/#/identity/users/\(pk)")
    }
}
