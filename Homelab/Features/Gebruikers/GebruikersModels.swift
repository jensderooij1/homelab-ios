import Foundation

// Modellen voor /api/users* (zie app/users.py in de webversie). Tijden komen als epoch-seconden
// (float) en worden ruim gedecodeerd; elk veld mag ontbreken of null zijn.

extension KeyedDecodingContainer {
    /// Epoch-seconden (getal) of een datumstring; anders `nil`.
    func gbDate(_ key: Key) -> Date? {
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return Date(timeIntervalSince1970: d) }
        if let s = try? decodeIfPresent(String.self, forKey: key) {
            if let d = Double(s) { return Date(timeIntervalSince1970: d) }
            return DateParsing.parse(s)
        }
        return nil
    }

    func gb<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }
}

/// Eén schakelbare toegang (een groep in de SSO-provider), zoals de backend hem beschrijft.
struct GBAccessOption: Decodable, Identifiable, Hashable {
    var key: String
    var group: String
    var label: String
    var cat: String          // own | data | admin
    var slug: String
    var sub: String
    /// Naam van een extra veld dat deze app nodig heeft (bijv. een bestaande gebruikersnaam in die app).
    /// Zelfde naam in het gebruikersobject en in de POST/PATCH-body.
    var needs: String?

    var id: String { key }
    var needsExtraField: Bool { !(needs ?? "").isEmpty }
    /// Beheerdersvariant van een andere optie (telt niet mee in de samenvatting).
    var isAdminVariant: Bool { key.hasSuffix("_admin") }

    enum CodingKeys: String, CodingKey { case key, group, label, cat, slug, sub, needs }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        group = c.gb(String.self, .group) ?? ""
        label = c.gb(String.self, .label) ?? key
        cat = c.gb(String.self, .cat) ?? "admin"
        slug = c.gb(String.self, .slug) ?? key
        sub = c.gb(String.self, .sub) ?? ""
        needs = c.gb(String.self, .needs)
    }
}

struct GBPassword: Decodable, Hashable {
    var set: Bool = false
    var at: Date?
    var by: String?          // self | admin

    enum CodingKeys: String, CodingKey { case set, at, by }
    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        set = c.gb(Bool.self, .set) ?? false
        at = c.gbDate(.at)
        by = c.gb(String.self, .by)
    }
}

struct GBInvite: Decodable, Hashable {
    var kind: String         // invite | reset
    var mail: String         // sent | failed | unconfirmed | none
    var at: Date?
    var expires: Date?
    var valid: Bool

    enum CodingKeys: String, CodingKey { case kind, mail, at, expires, valid }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        kind = c.gb(String.self, .kind) ?? "invite"
        mail = c.gb(String.self, .mail) ?? "none"
        at = c.gbDate(.at)
        expires = c.gbDate(.expires)
        valid = c.gb(Bool.self, .valid) ?? false
    }
}

struct GBApp: Decodable, Hashable, Identifiable {
    var slug: String
    var name: String
    var url: String
    var id: String { slug + name }

    enum CodingKeys: String, CodingKey { case slug, name, url }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        slug = c.gb(String.self, .slug) ?? ""
        name = c.gb(String.self, .name) ?? slug
        url = c.gb(String.self, .url) ?? ""
    }
}

struct GBActivity: Decodable, Hashable {
    var action: String
    var at: Date?
    var app: String?
    var place: String?

    enum CodingKeys: String, CodingKey { case action, at, app, place }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        action = c.gb(String.self, .action) ?? ""
        at = c.gbDate(.at)
        app = c.gb(String.self, .app)
        place = c.gb(String.self, .place)
    }
}

/// Gebruiker uit de lijst (`/api/users`) of het detail (`/api/users/{pk}`, met `apps` + `activity`).
struct GBUser: Decodable, Identifiable, Hashable {
    var pk: Int
    var username: String
    var name: String
    var email: String
    var isActive: Bool
    var isSuperuser: Bool
    var manageable: Bool
    var lastLogin: Date?
    var joined: Date?
    var password: GBPassword
    var passkeys: Int
    var groups: [String]
    var access: [String]
    /// Alle velden zoals de backend ze stuurt (voor app-specifieke velden die de opties beschrijven).
    var raw: [String: JSONValue]
    var status: String       // active | admin | disabled | never | invited
    var invite: GBInvite?
    var apps: [GBApp]?       // alleen detail
    var activity: [GBActivity]?
    /// Profielfoto (`/api/avatars/<naam>?v=…`), of `nil`.
    var avatarURL: String?

    var id: Int { pk }
    var isDetail: Bool { apps != nil }

    enum CodingKeys: String, CodingKey {
        case pk, username, name, email, groups, access, status, invite, apps, activity, password, passkeys, joined, manageable
        case isActive = "is_active", isSuperuser = "is_superuser", lastLogin = "last_login"
        case avatarURL = "avatar_url"
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        pk = try c.decode(Int.self, forKey: .pk)
        username = c.gb(String.self, .username) ?? "?"
        let n = c.gb(String.self, .name) ?? ""
        name = n.isEmpty ? username : n
        email = c.gb(String.self, .email) ?? ""
        isActive = c.gb(Bool.self, .isActive) ?? true
        isSuperuser = c.gb(Bool.self, .isSuperuser) ?? false
        manageable = c.gb(Bool.self, .manageable) ?? false
        lastLogin = c.gbDate(.lastLogin)
        joined = c.gbDate(.joined)
        password = c.gb(GBPassword.self, .password) ?? GBPassword()
        passkeys = c.gb(Int.self, .passkeys) ?? 0
        groups = c.gb([String].self, .groups) ?? []
        access = c.gb([String].self, .access) ?? []
        raw = (try? JSONValue(from: d))?.object ?? [:]
        status = c.gb(String.self, .status) ?? (isActive ? "active" : "disabled")
        invite = c.gb(GBInvite.self, .invite)
        apps = c.gb([GBApp].self, .apps)
        activity = c.gb([GBActivity].self, .activity)
        avatarURL = c.gb(String.self, .avatarURL)
    }
}

/// Laatst bekende mailtoestand (app-wachtwoord van de mailserver in de SSO-provider).
struct GBMailState: Decodable, Hashable {
    var last: String?
    var at: Date?
    var passwordSetAt: Date?
    var loginOkAt: Date?
    var loginError: String?
    // alleen /api/users-mail
    var host: String?
    var username: String?
    var from: String?

    enum CodingKeys: String, CodingKey {
        case last, at, host, username, from
        case passwordSetAt = "password_set_at", loginOkAt = "login_ok_at", loginError = "login_error"
    }
    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        last = c.gb(String.self, .last)
        at = c.gbDate(.at)
        passwordSetAt = c.gbDate(.passwordSetAt)
        loginOkAt = c.gbDate(.loginOkAt)
        loginError = c.gb(String.self, .loginError)
        host = c.gb(String.self, .host)
        username = c.gb(String.self, .username)
        from = c.gb(String.self, .from)
    }

    enum Tone { case ok, warn, bad }

    /// Zelfde regels als de webversie (`mailStatus()` in users.js).
    var status: (tone: Tone, label: String, sub: String) {
        let okAfter = (loginOkAt?.timeIntervalSince1970 ?? -1) > (at?.timeIntervalSince1970 ?? 0)
        if last == "unconfirmed" || (loginError != nil && !okAfter) {
            return (.bad, "Werkt niet", loginError ?? "De laatste mail kwam niet aan bij de mailserver")
        }
        if let ok = loginOkAt { return (.ok, "Werkt", "Wachtwoord getest en ingesteld \(ok.relativeDutch())") }
        if last == "sent" { return (.ok, "Werkt", "Laatste mail verstuurd \(at?.relativeDutch() ?? "")") }
        return (.warn, "Onbekend", "Nog niet getest vanuit Homelab")
    }
}

struct GBUsersResponse: Decodable {
    var users: [GBUser]
    var access: [GBAccessOption]
    var mail: GBMailState

    enum CodingKeys: String, CodingKey { case users, access, mail }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        users = (try? c.decode([GBLenient<GBUser>].self, forKey: .users))?.compactMap(\.value) ?? []
        access = (try? c.decode([GBLenient<GBAccessOption>].self, forKey: .access))?.compactMap(\.value) ?? []
        mail = c.gb(GBMailState.self, .mail) ?? GBMailState()
    }
}

/// Slaat één kapot element over in plaats van de hele lijst te laten mislukken.
struct GBLenient<T: Decodable>: Decodable {
    var value: T?
    init(from d: Decoder) throws { value = try? T(from: d) }
}

/// Antwoord van POST /api/users/{pk}/link (of `link` in POST /api/users; daar kan het ook `{error}` zijn).
struct GBLinkResult: Decodable, Hashable {
    var link: String?
    var mail: String?        // sent | unconfirmed | none
    var email: String?
    var expires: Date?
    var days: Int?
    var error: String?

    enum CodingKeys: String, CodingKey { case link, mail, email, expires, days, error }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        link = c.gb(String.self, .link)
        mail = c.gb(String.self, .mail)
        email = c.gb(String.self, .email)
        expires = c.gbDate(.expires)
        days = c.gb(Int.self, .days)
        error = c.gb(String.self, .error)
    }
}

struct GBCreateResponse: Decodable {
    var user: GBUser
    var link: GBLinkResult?
}

// MARK: - request bodies

/// Willekeurige JSON-sleutel (voor velden die de backend via `needs` benoemt).
struct GBDynamicKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

/// Extra veld uit `GBAccessOption.needs` (naam + waarde).
struct GBExtraField: Hashable {
    var key: String
    var value: String
}

struct GBPatchBody: Encodable {
    var name: String?
    var email: String?
    var isActive: Bool?
    var access: [String]?
    var extra: GBExtraField?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: GBDynamicKey.self)
        try c.encodeIfPresent(name, forKey: GBDynamicKey("name"))
        try c.encodeIfPresent(email, forKey: GBDynamicKey("email"))
        try c.encodeIfPresent(isActive, forKey: GBDynamicKey("is_active"))
        try c.encodeIfPresent(access, forKey: GBDynamicKey("access"))
        if let extra { try c.encode(extra.value, forKey: GBDynamicKey(extra.key)) }
    }
}

struct GBCreateBody: Encodable {
    var name: String
    var email: String
    var username: String?
    var access: [String]
    var extra: [GBExtraField] = []
    var invite: String       // mail | link

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: GBDynamicKey.self)
        try c.encode(name, forKey: GBDynamicKey("name"))
        try c.encode(email, forKey: GBDynamicKey("email"))
        try c.encodeIfPresent(username, forKey: GBDynamicKey("username"))
        try c.encode(access, forKey: GBDynamicKey("access"))
        for f in extra { try c.encode(f.value, forKey: GBDynamicKey(f.key)) }
        try c.encode(invite, forKey: GBDynamicKey("invite"))
    }
}

struct GBLinkBody: Encodable { var kind: String; var mail: Bool }
struct GBMailBody: Encodable { var password: String }

/// Wat het link-resultaatscherm toont.
struct GBLinkPresentation: Identifiable {
    let id = UUID()
    var pk: Int
    var name: String
    var kind: String         // invite | reset
    var result: GBLinkResult
    /// Belangrijkste app van diegene (voor de deeltekst), bijv. de eerste met een eigen account.
    var appName: String? = nil

    var title: String { kind == "invite" ? "Uitnodiging" : "Wachtwoord-reset" }
}
