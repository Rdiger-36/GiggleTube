import Foundation

/// Small files in the cache folder that let the app show something before the server has answered.
/// Everything in here belongs to the active profile and can be lost at any time.
nonisolated enum LocalStore {
    static var folder: URL { URL.cachesDirectory.appending(path: "LastSeen", directoryHint: .isDirectory) }

    /// Reads what was stored under a name.
    static func load<T: Decodable>(_ type: T.Type, _ name: String, in folder: URL = folder) -> T? {
        guard let data = try? Data(contentsOf: folder.appending(path: name + ".json")) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Stores a value under a name.
    static func save(_ value: some Encodable, _ name: String, in folder: URL = folder) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(path: name + ".json"), options: .atomic)
    }

    /// Forgets everything, because another profile or server follows.
    static func clear() { try? FileManager.default.removeItem(at: folder) }
}
