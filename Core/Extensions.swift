import SwiftUI

nonisolated extension URLError {
    /// Whether the server simply could not be reached.
    var isOffline: Bool { [.notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .timedOut, .dnsLookupFailed].contains(code) }
}

nonisolated extension SkipSegment {
    /// All categories with the names people know from SponsorBlock.
    static let categories = ["sponsor", "selfpromo", "interaction", "intro", "outro", "preview", "music_offtopic", "filler"]

    /// The name of a category.
    static func name(_ category: String) -> String {
        switch category {
        case "sponsor": String(localized: "Sponsor")
        case "selfpromo": String(localized: "Self promotion")
        case "interaction": String(localized: "Interaction reminder")
        case "intro": String(localized: "Intro")
        case "outro": String(localized: "Outro")
        case "preview": String(localized: "Preview")
        case "music_offtopic": String(localized: "Not music")
        case "filler": String(localized: "Filler")
        default: category
        }
    }

    /// The color of a category, as SponsorBlock uses it.
    static func color(_ category: String) -> Color {
        switch category {
        case "selfpromo": .yellow
        case "interaction": .purple
        case "intro": .cyan
        case "outro": .blue
        case "preview": .indigo
        case "music_offtopic": .orange
        case "filler": .brown
        default: .green
        }
    }

    var name: String { Self.name(category) }
    var color: Color { Self.color(category) }
}
