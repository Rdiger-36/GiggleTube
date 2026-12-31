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
