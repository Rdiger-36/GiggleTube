import Foundation

/// A link to a video on YouTube, on a YT Zero server or in the scheme of the app.
nonisolated struct VideoLink: Equatable, Sendable {
    var id: String
    var start: Double?

    /// The schemes of the app. The first one is used for new links, the old one keeps existing shortcuts working.
    private static let appSchemes = ["giggletube", "ytzero"]

    /// Reads the usual forms: watch pages, short links, Shorts, live and embedded videos.
    init?(_ text: String) {
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(), (["https", "http"] + Self.appSchemes).contains(scheme) else { return nil }
        /// Reads one value of the query.
        func query(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        let path = parts.path.split(separator: "/").map(String.init)
        let host = parts.host?.lowercased() ?? ""
        let candidate: String?
        if let value = query("v") { candidate = value }
        else if host == "youtu.be" { candidate = path.first }
        else if path.count >= 2, ["shorts", "live", "embed", "watch", "video"].contains(path[0]) { candidate = path[1] }
        else if Self.appSchemes.contains(scheme) { candidate = path.first }
        else { candidate = nil }
        guard let candidate, candidate.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil else { return nil }
        id = candidate
        start = (query("t") ?? query("start")).flatMap { Double($0.trimmingCharacters(in: ["s"])) }
    }

    /// Finds the first video link inside a longer text.
    static func first(in text: String) -> VideoLink? { text.split(whereSeparator: \.isWhitespace).lazy.compactMap { VideoLink(String($0)) }.first }

    /// The address that opens the video in the app.
    var appURL: URL {
        var parts = URLComponents()
        parts.scheme = Self.appSchemes[0]
        parts.host = "watch"
        parts.queryItems = [URLQueryItem(name: "v", value: id)] + (start.map { [URLQueryItem(name: "t", value: String(Int($0)))] } ?? [])
        return parts.url!
    }
}

extension VideoLink {
    /// Looks for a video link in everything that was shared or pasted.
    @MainActor static func first(in providers: [NSItemProvider]) async -> VideoLink? {
        for provider in providers {
            if let url = await load(URL.self, from: provider), let link = VideoLink(url.absoluteString) { return link }
            if let text = await load(String.self, from: provider), let link = first(in: text) { return link }
        }
        return nil
    }

    /// Reads one object.
    @MainActor private static func load<Value: _ObjectiveCBridgeable & Sendable>(_ type: Value.Type, from provider: NSItemProvider) async -> Value? where Value._ObjectiveCType: NSItemProviderReading {
        guard provider.canLoadObject(ofClass: type) else { return nil }
        return await withCheckedContinuation { continuation in _ = provider.loadObject(ofClass: type) { value, _ in continuation.resume(returning: value) } }
    }
}
