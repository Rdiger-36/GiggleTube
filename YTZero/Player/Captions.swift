import SwiftUI

/// A caption track the server offers for a video.
nonisolated struct CaptionTrack: Identifiable, Hashable, Decodable, Sendable {
    var lang: String
    var label: String?
    var id: String { lang }

    /// Picks the track for a language, first exactly and then by its main part.
    static func preferred(_ language: String, in tracks: [CaptionTrack]) -> CaptionTrack? {
        let main = language.prefix { $0 != "-" }.lowercased()
        return tracks.first { $0.lang.lowercased() == language.lowercased() }
            ?? tracks.first { $0.lang.prefix { $0 != "-" }.lowercased() == main } ?? tracks.first
    }
}

/// One caption with the time it is shown.
nonisolated struct Cue: Equatable, Codable, Sendable {
    var start: Double
    var end: Double
    var text: String
}

nonisolated enum WebVTT {
    /// Reads the cues of a WebVTT file. Styling, positions and unknown blocks are left out.
    static func parse(_ source: String) -> [Cue] {
        source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n").compactMap { block in
            let lines = block.components(separatedBy: "\n")
            guard let index = lines.firstIndex(where: { $0.contains("-->") }) else { return nil }
            let times = lines[index].components(separatedBy: "-->")
            guard times.count == 2, let start = seconds(times[0]), let end = seconds(times[1]), end > start else { return nil }
            let text = lines[(index + 1)...].map(plain).filter { !$0.isEmpty }.joined(separator: "\n")
            return text.isEmpty ? nil : Cue(start: start, end: end, text: text)
        }
    }

    /// Reads "01:02:03.400" or "02:03.400". Position settings may follow after a space.
    private static func seconds(_ text: String) -> Double? {
        guard let clock = text.split(separator: " ").first else { return nil }
        let parts = clock.split(separator: ":").map { Double($0) }
        guard (2...3).contains(parts.count), !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }

    /// Removes tags and resolves the entities that occur in captions.
    private static func plain(_ line: String) -> String {
        var text = line.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        for (entity, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&lrm;", ""), ("&rlm;", ""), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.trimmingCharacters(in: .whitespaces)
    }
}

/// The current caption in the style of the profile.
struct CaptionText: View {
    let text: String
    let preferences: Preferences
    let isFullscreen: Bool

    var body: some View {
        Text(text)
            // The stored size is meant for a large player.
            .font(.system(size: preferences.captionSize * (isFullscreen ? 1 : 0.75), weight: .medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color(hex: preferences.captionColor))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(.black.opacity(preferences.captionBackground), in: .rect(cornerRadius: 5))
            .padding(.horizontal, 20)
            .allowsHitTesting(false)
    }
}

extension Color {
    /// Reads "#rrggbb" and falls back to white.
    init(hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: ["#"]), radix: 16) ?? 0xffffff
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}
