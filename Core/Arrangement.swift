import SwiftUI

/// Which videos of a list are shown and in which order. The server only knows newest first, so the rest happens here.
nonisolated struct Arrangement: Hashable, Sendable {
    enum Order: String, CaseIterable, Sendable { case newest, oldest, random }
    enum Length: String, CaseIterable, Sendable { case any, short, medium, long }

    /// The two lists that can be arranged on their own.
    enum Scope: String, Sendable { case feed, shorts }

    var order = Order.newest
    /// How many days back the list goes, 0 for no limit.
    var days = 0
    var length = Length.any
    /// Whether the time of arrival counts instead of the publication.
    var byArrival = false

    /// Reads what the user has chosen for a list, for places that are not a view.
    static func stored(_ scope: Scope, in defaults: UserDefaults = .standard) -> Arrangement {
        Arrangement(order: defaults.string(forKey: scope.rawValue + "Order").flatMap(Order.init) ?? .newest, days: defaults.integer(forKey: scope.rawValue + "Days"),
                    length: defaults.string(forKey: scope.rawValue + "Length").flatMap(Length.init) ?? .any)
    }

    /// Everything but the plain order needs a look at more than one page.
    var needsAll: Bool { order != .newest }

    /// The earliest moment that is still shown.
    func start(now: Date = .now, calendar: Calendar = .current) -> Date? {
        // One day means today, so the limit is always a midnight.
        days > 0 ? calendar.date(byAdding: .day, value: 1 - days, to: calendar.startOfDay(for: now)) : nil
    }

    /// The moment that decides about the place of a video.
    func date(_ video: Video) -> Date? { (byArrival ? video.foundAt : nil) ?? video.publishedAt }

    /// Tells whether a video belongs into the list.
    func includes(_ video: Video, since start: Date?) -> Bool {
        if let start, (date(video) ?? .distantPast) < start { return false }
        guard length != .any else { return true }
        guard let seconds = Format.seconds(video.duration) else { return false }
        switch length {
        case .any: return true
        case .short: return seconds < 240
        case .medium: return (240...1200).contains(seconds)
        case .long: return seconds > 1200
        }
    }

    /// Sorts a complete list. The same seed always gives the same random order.
    func sorted(_ videos: [Video], seed: UInt64) -> [Video] {
        switch order {
        case .newest: videos
        case .oldest: videos.sorted { (date($0) ?? .distantPast, $0.id) < (date($1) ?? .distantPast, $1.id) }
        case .random: videos.map { (Self.scramble($0.id, seed), $0) }.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// Turns an id into a number that looks random but only depends on id and seed.
    private static func scramble(_ id: String, _ seed: UInt64) -> UInt64 {
        var value = id.utf8.reduce(seed ^ 0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        value = (value ^ (value >> 30)) &* 0xbf58_476d_1ce4_e5b9
        value = (value ^ (value >> 27)) &* 0x94d0_49bb_1331_11eb
        return value ^ (value >> 31)
    }
}

/// Keeps the arrangement of one list on this device.
@propertyWrapper
struct StoredArrangement: DynamicProperty {
    @AppStorage private var order: Arrangement.Order
    @AppStorage private var days: Int
    @AppStorage private var length: Arrangement.Length

    /// Binds to the stored values of a list.
    init(_ scope: Arrangement.Scope) {
        _order = AppStorage(wrappedValue: .newest, scope.rawValue + "Order")
        _days = AppStorage(wrappedValue: 0, scope.rawValue + "Days")
        _length = AppStorage(wrappedValue: .any, scope.rawValue + "Length")
    }

    var wrappedValue: Arrangement {
        get { Arrangement(order: order, days: days, length: length) }
        nonmutating set {
            order = newValue.order
            days = newValue.days
            length = newValue.length
        }
    }

    var projectedValue: Binding<Arrangement> { Binding { wrappedValue } set: { wrappedValue = $0 } }
}

/// The choices for one list, usable in a menu and in a form.
struct ArrangementPickers: View {
    let scope: Arrangement.Scope
    @Binding var arrangement: Arrangement

    var body: some View {
        Picker("Order", selection: $arrangement.order) {
            Label("Newest first", systemImage: "arrow.down").tag(Arrangement.Order.newest)
            Label("Oldest first", systemImage: "arrow.up").tag(Arrangement.Order.oldest)
            Label("Random", systemImage: "shuffle").tag(Arrangement.Order.random)
        }
        Picker("Period", selection: $arrangement.days) {
            Text("Everything").tag(0)
            Text("Today").tag(1)
            Text("Last 3 days").tag(3)
            Text("Last week").tag(7)
            Text("Last month").tag(30)
            Text("Last 3 months").tag(90)
            Text("Last year").tag(365)
        }
        // Shorts have no length worth choosing.
        if scope == .feed {
            Picker("Length", selection: $arrangement.length) {
                Text("Any length").tag(Arrangement.Length.any)
                Text("Under 4 minutes").tag(Arrangement.Length.short)
                Text("4 to 20 minutes").tag(Arrangement.Length.medium)
                Text("Over 20 minutes").tag(Arrangement.Length.long)
            }
        }
    }
}

/// The button that opens the choices.
struct ArrangementMenu: View {
    let scope: Arrangement.Scope
    @Binding var arrangement: Arrangement
    /// Mixes a random list again.
    let shuffle: () -> Void

    var body: some View {
        Menu {
            if arrangement.order == .random { Button("Shuffle again", systemImage: "shuffle", action: shuffle) }
            ArrangementPickers(scope: scope, arrangement: $arrangement).pickerStyle(.menu)
        } label: {
            Label("Sort and filter", systemImage: arrangement == Arrangement() ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
        }
    }
}
