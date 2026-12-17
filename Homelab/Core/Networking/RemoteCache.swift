import Foundation
import CryptoKit

/// Small on-device cache for backend files that rarely change (app catalogue, icons, name maps),
/// in the Caches directory so iOS may purge it. Keyed by request path.
enum RemoteCache {
    private static let directory: URL? = {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = base.appendingPathComponent("remote", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static func file(for path: String) -> URL? {
        let digest = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory?.appendingPathComponent(digest)
    }

    static func read(_ path: String) -> Data? {
        guard let url = file(for: path) else { return nil }
        return try? Data(contentsOf: url)
    }

    static func write(_ data: Data, for path: String) {
        guard let url = file(for: path) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
