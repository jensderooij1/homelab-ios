import Foundation
import Security

/// Wat de app en de widget-extensie delen: de bundle-id van de app, het teamvoorvoegsel,
/// de gedeelde Keychain-groep en de App Group-map.
///
/// Sideload-tools (SideStore/AltStore/Sideloadly) ondertekenen opnieuw en passen daarbij
/// bundle-id's en App Group-namen aan (vaak met het team-ID erachter). Daarom wordt alles
/// hier tijdens het draaien bepaald in plaats van vastgezet. Zie "Widgets" in ARCHITECTURE.md.
enum SharedEnvironment {
    /// `true` in de widget-extensie.
    static let isExtension = Bundle.main.bundleURL.pathExtension == "appex"

    /// Bundle van de app (ook vanuit de extensie: `Homelab.app/PlugIns/X.appex` → `Homelab.app`).
    static let hostAppBundle: Bundle = {
        guard isExtension else { return .main }
        let url = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        return Bundle(url: url) ?? .main
    }()

    /// Bundle-id van de app zoals hij nu geïnstalleerd is (na opnieuw ondertekenen).
    static let appBundleID: String = {
        let id = hostAppBundle.bundleIdentifier ?? Bundle.main.bundleIdentifier ?? "homelab"
        return id.hasSuffix(".widgets") ? String(id.dropLast(".widgets".count)) : id
    }()

    /// Team-ID (Keychain-voorvoegsel), uitgelezen via een klein proefitem. `nil` als de Keychain niet werkt.
    static let teamPrefix: String? = {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "homelab.team-probe",
            kSecAttrAccount as String: "probe",
            kSecReturnAttributes as String: true,
        ]
        var result: CFTypeRef?
        var status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            var add = query
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(add as CFDictionary, &result)
        }
        guard status == errSecSuccess, let attrs = result as? [String: Any],
              let group = attrs[kSecAttrAccessGroup as String] as? String,
              let prefix = group.split(separator: ".").first, !prefix.isEmpty else { return nil }
        return String(prefix)
    }()

    /// Keychain-groep die app en widget allebei mogen lezen: `<team>.<app-bundle-id>`
    /// (dezelfde naam als de standaardgroep van de app, dus bestaande tokens blijven gewoon werken).
    static var keychainGroup: String? { teamPrefix.map { "\($0).\(appBundleID)" } }

    /// Eerste App Group waarvoor iOS een map geeft (= waarvoor we het recht hebben).
    static let appGroupID: String? = {
        var candidates: [String] = []
        for bundle in [hostAppBundle, Bundle.main] {
            if let groups = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] { candidates += groups }
        }
        let runtime = "group." + appBundleID
        candidates.append(runtime)
        if let team = teamPrefix { candidates.append(runtime + "." + team) }
        if let configured = hostAppBundle.object(forInfoDictionaryKey: "HLAppGroup") as? String,
           configured.hasPrefix("group."), !configured.contains("$(") {
            candidates.append(configured)
            if let team = teamPrefix { candidates.append(configured + "." + team) }
        }
        var seen = Set<String>()
        for id in candidates where seen.insert(id).inserted {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil { return id }
        }
        return nil
    }()

    /// Map voor snapshots, afbeeldingen en het refresh-slot. In de App Group als die er is,
    /// anders de eigen cachemap (dan delen app en widget niets, maar werkt alles nog).
    static let sharedDirectory: URL = {
        let base: URL
        if let id = appGroupID, let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
            base = group.appendingPathComponent("Library/Caches", isDirectory: true)
        } else {
            base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        }
        let dir = base.appendingPathComponent("HomelabWidgets", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static var hasAppGroup: Bool { appGroupID != nil }
}

/// Bestandsslot tussen processen (app + widget), via `flock` op een bestand in de gedeelde map.
final class CrossProcessLock {
    private let fd: Int32

    private init(fd: Int32) { self.fd = fd }

    /// Wacht maximaal `timeout` seconden op het slot; `nil` als dat niet lukt (dan gaat de aanroeper zonder slot door).
    static func acquire(_ name: String, timeout: TimeInterval = 15) async -> CrossProcessLock? {
        let path = SharedEnvironment.sharedDirectory.appendingPathComponent("\(name).lock").path
        let fd = open(path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return nil }
        let deadline = Date().addingTimeInterval(timeout)
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            if Date() > deadline { close(fd); return nil }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return CrossProcessLock(fd: fd)
    }

    func release() {
        flock(fd, LOCK_UN)
        close(fd)
    }
}
