import Foundation
import Observation

/// Finds out what somebody likes to watch and turns it into searches.
nonisolated enum Interests {
    /// A title or a tag, and how much it says about the taste.
    struct Seed: Sendable {
        var text: String
        var weight: Double
    }

    /// Words that say nothing about a topic, in the languages most titles use.
    private static let filler: Set<String> = Set("""
        about after again all also another and are because been before being best but can could did does doing ever every first for from get gets got had has have here how
        into its just know last like made make makes making more most much need never new not now off one only other our out over part really should still than that the their
        them then there these they this those through time today too top two until very was way were what when where which while who why will with without world would year
        years you your
        aber alle alles als auch auf aus bei beim bis das dass dein deine dem den denn der des die dies diese dieser doch durch ein eine einem einen einer eines erste etwas
        euch euer für gegen geht gibt habe haben hat hier ich ihr ihre immer ist jetzt kann kein keine können macht man mehr mein meine mich mit nach neu neue neuen nicht noch
        nur oder ohne schon sehr sein sich sie sind über und uns unser unsere viel vom von vor wann war warum was weil wenn wer werden wie wieder wir wird zum zur
        avec ces cette comme dans des elle est les leur mais nous par pas plus pour que qui sans ses son sont sur une vos votre vous
        como con del esta este las los más muy para pero por porque qué ser sin sobre una uno
        channel clip episode feat folge full fps highlights live official offizielles podcast promo review shorts stream teaser teil trailer uhd video videos watch youtube
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Splits a text into the words that may say something.
    static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "-" }
            .map { $0.trimmingCharacters(in: ["-"]) }
            .filter { (3...30).contains($0.count) && !filler.contains($0) && $0.first?.isNumber == false }
    }

    /// Builds searches of two words that stood together in a title. Each turn goes on with the next interests, so asking again brings something else.
    static func searches(_ seeds: [Seed], count: Int, turn: Int = 0) -> [String] {
        let titles = seeds.map { (words: Set(words($0.text)), weight: $0.weight) }.filter { !$0.words.isEmpty }
        var weight: [String: Double] = [:], spread: [String: Double] = [:]
        for title in titles { for word in title.words { weight[word, default: 0] += title.weight; spread[word, default: 0] += 1 } }
        // A word that stands everywhere says less than its number suggests.
        let score = weight.reduce(into: [String: Double]()) { $0[$1.key] = $1.value * (0.75 + log(1 + Double(titles.count) / spread[$1.key, default: 1])) }
        let ranked = score.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(count * 5).map(\.key)
        guard !ranked.isEmpty else { return [] }
        var used: Set<String> = [], result: [String] = []
        for step in ranked.indices where result.count < count {
            let word = ranked[(turn * count + step) % ranked.count]
            guard used.insert(word).inserted else { continue }
            var partners: [String: Double] = [:]
            for title in titles where title.words.contains(word) { for other in title.words where !used.contains(other) { partners[other, default: 0] += title.weight } }
            let partner = partners.max { ($0.value, score[$0.key] ?? 0, $1.key) < ($1.value, score[$1.key] ?? 0, $0.key) }?.key
            if let partner { used.insert(partner) }
            result.append([word, partner].compactMap(\.self).joined(separator: " "))
        }
        return result
    }
}

/// Suggests videos of channels the profile does not follow. The server only ranks what it already has, so the app searches YouTube through it.
@Observable
final class Discover {
    /// What was found, kept for the next start.
    private struct Kept: Codable {
        var videos: [Video]
        var date: Date
        var turn: Int
    }

    /// What the user does not want to see again. It belongs to one profile of one server.
    private struct Hidden: Codable {
        var videos: [String] = []
        var channels: [String] = []
        /// The titles of the channels. Versions before the list of hidden channels stored none.
        var titles: [String: String]?
    }

    private(set) var videos: [Video] = []
    private(set) var isLoading = false
    private(set) var failure: String?
    /// Whether anything was looked for yet.
    private(set) var hasAsked = false
    private var hidden = Hidden()
    var hidesAnything: Bool { !hidden.videos.isEmpty || !hidden.channels.isEmpty }

    @ObservationIgnored private var date = Date.distantPast
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var owner: String?
    @ObservationIgnored private var running: Task<Void, Never>?

    /// How many searches one load costs. Each one is a request of the server to YouTube.
    private static let searches = 4
    private static let perChannel = 2
    /// New suggestions come by themselves once a day.
    private static let lifetime: TimeInterval = 86_400

    /// Whether the user wants suggestions. Off at first, because words from the history go to YouTube.
    static var isOn: Bool { UserDefaults.standard.bool(forKey: DeviceSetting.discovers) }

    /// Takes over the profile with its last suggestions.
    func use(_ session: Session) {
        let owner = session.api.map { "\($0.base.absoluteString)#\(session.profile?.id ?? 0)" }
        guard owner != self.owner else { return }
        running?.cancel()
        running = nil
        isLoading = false
        failure = nil
        self.owner = owner
        let kept = owner == nil ? nil : LocalStore.load(Kept.self, "discover")
        hidden = owner.flatMap { UserDefaults.standard.data(forKey: Self.hiddenKey($0)) }.flatMap { try? JSONDecoder().decode(Hidden.self, from: $0) } ?? Hidden()
        videos = kept?.videos ?? []
        date = kept?.date ?? .distantPast
        turn = kept?.turn ?? 0
        hasAsked = kept != nil
    }

    /// Looks for suggestions when there are none or only old ones, or whenever the user asks for others.
    func load(_ api: APIClient?, again: Bool = false) async {
        guard Self.isOn, let api else { return }
        if let running { return await running.value }
        guard again || videos.isEmpty || Date.now.timeIntervalSince(date) > Self.lifetime else { return }
        isLoading = true
        failure = nil
        let task = Task {
            do {
                let found = try await find(api)
                guard !Task.isCancelled else { return }
                videos = found
                date = .now
                turn += 1
                keep()
            } catch { if !Task.isCancelled { failure = error.localizedDescription } }
            guard !Task.isCancelled else { return }
            hasAsked = true
            isLoading = false
            running = nil
        }
        running = task
        await task.value
    }

    /// Reads the interests from the server and searches for them.
    private func find(_ api: APIClient) async throws -> [Video] {
        async let history = api.videos(.history)
        async let liked = api.videos(.liked)
        async let tags = api.tags()
        async let channels = api.channels()
        async let feed = api.videos(.feed(tags: [], byArrival: false))
        let followed = try await Set(channels.map(\.id))
        let seen = (try? await history) ?? [], loved = (try? await liked) ?? []
        // Likes say most. The newest videos of the subscriptions help a profile that has not watched much yet.
        let seeds = loved.map { Interests.Seed(text: $0.title, weight: 6) } + seen.map { Interests.Seed(text: $0.title, weight: 3) }
            + ((try? await tags) ?? []).map { Interests.Seed(text: $0.name, weight: 8) } + ((try? await feed) ?? []).map { Interests.Seed(text: $0.title, weight: 1) }
        var lists: [[Video]] = [], problem: (any Error)?
        for search in Interests.searches(seeds, count: Self.searches, turn: turn) {
            try Task.checkCancellation()
            do {
                let found = try await api.search(search).videos
                Collaborations.shared.learn(from: found)
                lists.append(found)
            } catch { problem = error }
        }
        if lists.isEmpty, let problem { throw problem }
        return Self.pick(lists, followed: followed.union(hidden.channels), known: Set((seen + loved).map(\.id) + hidden.videos), perChannel: Self.perChannel)
    }

    /// Mixes the results of all searches and leaves out what is known, followed, short or live.
    nonisolated static func pick(_ lists: [[Video]], followed: Set<String>, known: Set<String>, perChannel: Int) -> [Video] {
        var result: [Video] = [], ids = known, count: [String: Int] = [:]
        for place in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where place < list.count {
                let video = list[place]
                // Without a length it is a live stream, and up to a minute it is most likely a Short.
                guard let channel = video.channelId, !followed.contains(channel), !video.watched, let length = Format.seconds(video.duration), length > 60,
                      count[channel, default: 0] < perChannel, ids.insert(video.id).inserted else { continue }
                count[channel, default: 0] += 1
                result.append(video)
            }
        }
        return result
    }

    /// Tells whether a video is one of the suggestions.
    func suggests(_ video: Video) -> Bool { videos.contains { $0.id == video.id } }

    /// Tells whether the user does not want to see a video, or anything of its channel.
    func isHidden(_ video: Video) -> Bool { hidden.videos.contains(video.id) || video.channelId.map(hidesChannel) == true }

    /// Tells whether the user does not want suggestions of a channel.
    func hidesChannel(_ id: String) -> Bool { hidden.channels.contains(id) }

    /// The hidden channels, the newest first.
    var hiddenChannels: [(id: String, title: String)] { hidden.channels.reversed().map { ($0, hidden.titles?[$0] ?? $0) } }

    /// Never suggests this video again.
    func hide(_ video: Video) {
        hidden.videos = Array((hidden.videos.filter { $0 != video.id } + [video.id]).suffix(500))
        videos.removeAll { $0.id == video.id }
        keep()
    }

    /// Never suggests this channel again.
    func hideChannel(_ id: String, title: String) {
        if !hidesChannel(id) { hidden.channels.append(id) }
        hidden.titles = (hidden.titles ?? [:]).merging([id: title]) { $1 }
        videos.removeAll { $0.channelId == id }
        keep()
    }

    /// Allows suggestions of a channel again.
    func showChannel(_ id: String) {
        hidden.channels.removeAll { $0 == id }
        hidden.titles?[id] = nil
        keep()
    }

    /// Asks the server for the titles of channels that were hidden before the app stored them.
    func nameHiddenChannels(_ api: APIClient?) async {
        for id in hidden.channels where hidden.titles?[id] == nil {
            guard let title = try? await api?.about(id).title, hidesChannel(id) else { continue }
            hidden.titles = (hidden.titles ?? [:]).merging([id: title]) { $1 }
            keep()
        }
    }

    /// Suggests everything again that was hidden.
    func forgetHidden() {
        hidden = Hidden()
        keep()
    }

    /// Stores the suggestions and what is hidden.
    private func keep() {
        guard let owner else { return }
        LocalStore.save(Kept(videos: videos, date: date, turn: turn), "discover")
        UserDefaults.standard.set(try? JSONEncoder().encode(hidden), forKey: Self.hiddenKey(owner))
    }

    /// The place for the hidden videos of a profile.
    private static func hiddenKey(_ owner: String) -> String { "discoverHidden " + owner }
}
