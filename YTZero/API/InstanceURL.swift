import Foundation

nonisolated enum InstanceURL {
    /// Turns what the user typed into an origin, or returns nil. Hosts in the local network default to HTTP.
    static func normalize(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) == nil {
            let host = text.split(whereSeparator: { "/:".contains($0) }).first.map(String.init) ?? ""
            text = (isPrivate(host) ? "http://" : "https://") + text
        }
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, ["", "/", "/api", "/api/"].contains(parts.path)
        else { return nil }
        var origin = URLComponents()
        origin.scheme = scheme
        origin.host = host
        origin.port = parts.port
        return origin.url
    }

    /// Whether a host belongs to the local network and is therefore usually served without TLS.
    static func isPrivate(_ host: String) -> Bool {
        let name = host.lowercased()
        if name == "localhost" || name.hasSuffix(".local") { return true }
        let octets = name.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4 else { return false }
        return octets[0] == 127 || octets[0] == 10 || (octets[0] == 192 && octets[1] == 168)
            || (octets[0] == 172 && (16...31).contains(octets[1]))
    }
}

/// A link to a video on YouTube, on a YT Zero server or in the scheme of the app.
nonisolated struct VideoLink: Equatable, Sendable {
    var id: String
    var start: Double?

    /// Reads the usual forms: watch pages, short links, Shorts, live and embedded videos.
    init?(_ text: String) {
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(), ["https", "http", "ytzero"].contains(scheme) else { return nil }
        /// Reads one value of the query.
        func query(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        let path = parts.path.split(separator: "/").map(String.init)
        let host = parts.host?.lowercased() ?? ""
        let candidate: String?
        if let value = query("v") { candidate = value }
        else if host == "youtu.be" { candidate = path.first }
        else if path.count >= 2, ["shorts", "live", "embed", "watch", "video"].contains(path[0]) { candidate = path[1] }
        else if scheme == "ytzero" { candidate = path.first }
        else { candidate = nil }
        guard let candidate, candidate.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil else { return nil }
        id = candidate
        start = (query("t") ?? query("start")).flatMap { Double($0.trimmingCharacters(in: ["s"])) }
    }
}
