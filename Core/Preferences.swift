import SwiftUI

/// Typed access to the settings of a profile. The server stores all of them as text.
nonisolated struct Preferences: Equatable, Sendable {
    var values: [String: String] = [:]

    /// Reads a switch. An unknown value keeps the default.
    func isOn(_ key: String, default fallback: Bool = false) -> Bool {
        switch values[key] {
        case "1": true
        case "0": false
        default: fallback
        }
    }

    /// Reads a number inside a range.
    func number(_ key: String, default fallback: Double, in range: ClosedRange<Double>) -> Double {
        guard let value = values[key].flatMap(Double.init), value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    /// Reads a list stored as JSON.
    func list(_ key: String) -> [String] {
        values[key].flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
    }

    var speed: Float { Float(number("player_speed", default: 1, in: 0.1...4)) }
    /// The speeds to offer, including the ones the profile added.
    var speeds: [Float] { Array(Set([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2] + list("player_speed_options").compactMap(Float.init))).sorted() }
    /// The SponsorBlock categories the profile wants skipped, empty when switched off.
    var skipCategories: [String] { isOn("sponsorblock_enabled") ? list("sponsorblock_categories") : [] }
    var startsOnOpen: Bool { isOn("watch_autoplay_on_load", default: true) }
    var showsRelated: Bool { isOn("watch_show_related", default: true) }
    /// Older servers stored a plain 1 for loading comments while scrolling.
    var loadsCommentsEarly: Bool { ["1", "scroll", "auto"].contains(values["watch_show_comments"] ?? "") }
    var frameRate: Double { number("enhance_frame_fps", default: 30, in: 1...240) }
    var captionsOn: Bool { isOn("player_cc") }
    var captionSize: Double { number("player_sub_size", default: 19, in: 12...48) }
    var captionBackground: Double { number("player_sub_bg", default: 75, in: 0...100) / 100 }
    var captionColor: String { values["player_sub_color"] ?? "#ffffff" }
    var captionLanguage: String { language(values["player_cc_lang"]) }
    /// How many comments the profile wants to load at first.
    var commentLimit: Int { values["watch_comments_limit"].flatMap { Int($0) } ?? 100 }
    var showsShorts: Bool { values["show_shorts"] != "disabled" }
    static let postsKey = "channel_posts_tab"
    var showsPosts: Bool { isOn(Self.postsKey) }
    var sortsByArrival: Bool { values["feed_sort"] == "arrival" }
    var usesDeArrow: Bool { isOn("dearrow_titles_enabled") || isOn("dearrow_thumbnails_enabled") }
    var watchedStyle: String { values["watched_style"] ?? "dimmed" }

    /// Resolves the word "profile", which stands for the language of the profile.
    private func language(_ value: String?) -> String {
        guard let value, value != "profile" else { return values["language"] ?? "en" }
        return value
    }
}

/// What a playing video does when the user leaves the app or locks the phone.
nonisolated enum LeavingAction: String, CaseIterable, Sendable {
    case picture, sound, pause
    static let key = "whenLeaving"

    /// The stored choice. Older versions kept two switches, which still count until the user chooses again.
    static func current(_ defaults: UserDefaults = .standard) -> LeavingAction {
        if let stored = defaults.string(forKey: key).flatMap(LeavingAction.init) { return stored }
        /// Reads one of the old switches, which were on by default.
        func old(_ key: String) -> Bool { defaults.object(forKey: key) as? Bool ?? true }
        return old("startsPictureInPicture") ? .picture : old("playsInBackground") ? .sound : .pause
    }

    var title: LocalizedStringResource {
        switch self {
        case .picture: "Picture in Picture"
        case .sound: "Sound only"
        case .pause: "Pause"
        }
    }
}

/// Settings that belong to this device and never reach the server.
nonisolated enum DeviceSetting {
    static let fillsShorts = "shortsFill"
    /// Whether Shorts leave the feed once the user has scrolled past them.
    static let dropsSeenShorts = "dropsSeenShorts"
    static let swipesTabs = "swipeTabs"
    static let showsStarted = "showsStarted"
    static let jumpSeconds = "jumpSeconds"
    static let showsPlanned = "showsPlanned"
    /// The accent color, see `Accent`.
    static let accent = "accentColor"
    /// Whether timelines stay red whatever the accent color is.
    static let redTimeline = "redTimeline"
    /// Whether the search also lists channels the profile does not follow.
    static let findsForeignChannels = "findsForeignChannels"
    /// Whether opening such a channel lets the server look up its videos.
    static let readsForeignChannels = "readsForeignChannels"
    /// Whether the app offers to open a link that was copied elsewhere.
    static let offersCopiedLinks = "offersCopiedLinks"
    /// Whether the player counts down what is left instead of counting up.
    static let showsRemaining = "showsRemainingTime"
    /// Whether the next two videos appear over the last seconds of a video.
    static let showsEndCards = "showsEndCards"
    /// Whether a tap on a video asks what to do while others wait in the queue.
    static let asksWithQueue = "asksWithQueue"
    /// Whether the app looks for videos of channels the profile does not follow.
    static let discovers = "discovers"

    /// The seconds of a double tap.
    static var jump: Double {
        let value = UserDefaults.standard.double(forKey: jumpSeconds)
        return value > 0 ? value : 10
    }
}
