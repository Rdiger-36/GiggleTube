import Foundation
import Testing
@testable import GiggleTube

/// Decodes one video from JSON text.
private func video(_ json: String) throws -> Video { try JSONDecoder().decode(Video.self, from: Data(json.utf8)) }

struct ModelTests {
    /// Endpoints return different subsets, so an id must be enough.
    @Test func decodesOnlyAnId() throws {
        let result = try video(#"{"video_id":"abc"}"#)
        #expect(result.id == "abc" && result.liveStatus == "none" && result.progress == nil)
    }

    /// Some database backends return numbers as strings.
    @Test func readsNumbersFromStrings() throws {
        let result = try video(#"{"video_id":"abc","views":"1200","watched":"1","is_short":null}"#)
        #expect(result.views == 1200 && result.watched && !result.isShort)
    }

    /// ISO 8601 and the plain database form name the same moment.
    @Test func parsesBothDateForms() {
        let iso = ServerDate.parse("2026-12-31T18:00:31+00:00")
        #expect(iso != nil && iso == ServerDate.parse("2026-12-31 18:00:31"))
        #expect(ServerDate.parse("2026-12-31T18:00:31.000Z") == iso)
        #expect(ServerDate.parse("soon") == nil)
    }

    /// The first and last seconds do not count as started.
    @Test(arguments: [(3.0, 0.0), (120.0, 120.0), (597.0, 0.0)])
    func resumesOnlyInTheMiddle(position: Double, expected: Double) throws {
        #expect(try video(#"{"video_id":"a","watch_position":\#(position),"watch_duration":600}"#).resumePosition == expected)
    }

    /// A finished video starts at the beginning.
    @Test func watchedVideoStartsOver() throws {
        #expect(try video(#"{"video_id":"a","watch_position":120,"watch_duration":600,"watched":1}"#).resumePosition == 0)
    }
}

struct AddressTests {
    /// The first and last seconds do not count as started.
    @Test(arguments: [
        ("yt.example.com", "https://yt.example.com"), ("192.168.1.9:22700", "http://192.168.1.9:22700"),
        ("localhost:3901", "http://localhost:3901"), ("https://yt.example.com/", "https://yt.example.com"),
        (" http://nas.local:3001/api ", "http://nas.local:3001"),
    ])
    func normalizes(input: String, expected: String) { #expect(InstanceURL.normalize(input)?.absoluteString == expected) }

    /// Other schemes, credentials and paths are not accepted.
    @Test(arguments: ["", "ftp://host", "https://user:secret@host", "https://host/sub/path"])
    func refuses(input: String) { #expect(InstanceURL.normalize(input) == nil) }
}

struct PlaybackTests {
    let api = APIClient(base: URL(string: "https://yt.example.com")!, token: "t")

    /// Builds a ticket for an address.
    private func ticket(_ url: String) -> PlaybackTicket { PlaybackTicket(ticket: "x", url: url, contentType: "hls", expiresIn: 900) }

    /// Relative stream addresses resolve against the paired server.
    @Test func resolvesStreamOnOwnServer() throws {
        let url = try api.streamURL(ticket("/api/videos/abc/direct-hls/index.m3u8?media_ticket=x"))
        #expect(url.absoluteString == "https://yt.example.com/api/videos/abc/direct-hls/index.m3u8?media_ticket=x")
    }

    /// A stream from anywhere else is refused.
    @Test(arguments: ["https://evil.example/api/videos/abc/stream", "http://yt.example.com/api/videos/abc/stream", "/other"])
    func refusesForeignStreams(url: String) { #expect(throws: APIError.self) { try api.streamURL(ticket(url)) } }

    /// Pictures use the proxy and carry the token.
    @Test func picturesGoThroughTheServer() {
        let request = api.imageRequest("https://i.ytimg.com/vi/a/hq720.jpg?sqp=a+b", strict: true)
        #expect(request?.url?.host == "yt.example.com" && request?.url?.query?.contains("%2B") == true)
        #expect(request?.value(forHTTPHeaderField: "Authorization") == "Bearer t")
    }

    /// Only skippable parts of the asked video remain.
    @Test func picksOwnSkippableSegments() throws {
        let json = #"[{"videoID":"a","segments":[{"segment":[9,12],"category":"sponsor","actionType":"skip"},{"segment":[0,0],"category":"sponsor"},{"segment":[1,2],"category":"sponsor","actionType":"mute"}]},{"videoID":"b","segments":[{"segment":[1,2],"category":"sponsor"}]}]"#
        #expect(try SponsorBlock.decode(Data(json.utf8), id: "a") == [SkipSegment(start: 9, end: 12, category: "sponsor")])
    }

    /// Seconds become a clock, broken values become zero.
    @Test(arguments: [(0.0, "0:00"), (65.4, "1:05"), (3723.0, "1:02:03"), (Double.nan, "0:00")])
    func formatsClock(seconds: Double, expected: String) { #expect(Format.clock(seconds) == expected) }

    @Test func describesPosition() {
        #expect(Format.position(42.9, of: 634.2, remaining: false) == "0:42 / 10:34")
        #expect(Format.position(42.9, of: 634.2, remaining: true) == "-9:52 / 10:34")
        #expect(Format.position(640, of: 634.2, remaining: true) == "-0:00 / 10:34")
        #expect(Format.position(5, of: .nan, remaining: true) == "-0:00 / 0:00")
    }
}

struct FloatingPlayerTests {
    /// Only a quick swipe down from a lower corner closes the player.
    @Test func recognizesThrow() {
        let down = CGSize(width: 5, height: 60)
        #expect(FloatingPlayer.isThrownAway(translation: down, velocity: CGSize(width: 100, height: 1500), from: .bottomTrailing))
        #expect(!FloatingPlayer.isThrownAway(translation: down, velocity: CGSize(width: 100, height: 200), from: .bottomTrailing))
        #expect(!FloatingPlayer.isThrownAway(translation: down, velocity: CGSize(width: 100, height: 1500), from: .topLeading))
        #expect(!FloatingPlayer.isThrownAway(translation: down, velocity: CGSize(width: -1400, height: 1500), from: .bottomTrailing))
    }

    let area = CGSize(width: 400, height: 800)

    /// The released window goes to the corner of its quarter.
    @Test func snapsToNearestCorner() {
        #expect(Corner.nearest(to: CGPoint(x: 10, y: 10), in: area) == .topLeading)
        #expect(Corner.nearest(to: CGPoint(x: 390, y: 10), in: area) == .topTrailing)
        #expect(Corner.nearest(to: CGPoint(x: -50, y: 900), in: area) == .bottomLeading)
        #expect(Corner.nearest(to: CGPoint(x: 390, y: 700), in: area) == .bottomTrailing)
    }

    /// The width stays usable and inside the screen.
    @Test func limitsWidth() {
        #expect(FloatingPlayer.clamp(20, in: area) == 150)
        #expect(FloatingPlayer.clamp(900, in: area) == 376)
    }

    /// Tabs end at both sides.
    @Test func tabsHaveNeighbours() {
        let full = AppTab.bar(AppTab.standard, showsShorts: true), short = AppTab.bar(AppTab.standard, showsShorts: false)
        #expect(AppTab.neighbour(in: full, of: .home, 1) == .shorts && AppTab.neighbour(in: full, of: .home, -1) == nil && AppTab.neighbour(in: full, of: .library, 1) == nil)
        #expect(AppTab.neighbour(in: short, of: .home, 1) == .subscriptions && AppTab.neighbour(in: short, of: .subscriptions, -1) == .home)
    }
}

struct CaptionTests {
    /// Cues lose their tags and entities, everything that is no cue is skipped.
    @Test func parsesCues() {
        let cues = WebVTT.parse("WEBVTT\nKind: captions\n\n00:00:05.040 --> 00:00:09.440 align:start\nOne&nbsp;\n<c>two</c> &amp; three\n\nNOTE x\n\n01:00:00.000 --> 01:00:01.500\nLate")
        #expect(cues == [Cue(start: 5.04, end: 9.44, text: "One\ntwo & three"), Cue(start: 3600, end: 3601.5, text: "Late")])
    }

    /// The exact language wins, then its main part, then whatever there is.
    @Test func picksTrack() {
        let tracks = [CaptionTrack(lang: "en"), CaptionTrack(lang: "de-DE")]
        #expect(CaptionTrack.preferred("de", in: tracks)?.lang == "de-DE")
        #expect(CaptionTrack.preferred("ja", in: tracks)?.lang == "en")
        #expect(CaptionTrack.preferred("de", in: []) == nil)
    }
}

struct QualityTests {
    let options = try! JSONDecoder().decode(StreamOptions.self, from: Data(#"{"qualities":[{"id":"2160-av01","resolution":2160,"fps":60,"codec":"av01"},{"id":"1080-av01","resolution":1080,"fps":60,"codec":"av01"},{"id":"1080-avc1","resolution":1080,"fps":60,"codec":"avc1"},{"id":"360-avc1","resolution":360,"fps":30,"codec":"avc1"}],"audioTracks":[],"defaultQuality":"1080-avc1"}"#.utf8))

    /// H.264 is preferred, AV1 only fills in where nothing else exists.
    @Test func listsPlayable() {
        #expect(options.playable(av1: true).map(\.id) == ["2160-av01", "1080-avc1", "360-avc1"])
        #expect(options.playable(av1: false).map(\.id) == ["1080-avc1", "360-avc1"])
    }

    /// The wanted resolution is an upper limit.
    @Test func picksBest() {
        #expect(options.best(upTo: 1440, av1: true)?.id == "1080-avc1")
        #expect(options.best(upTo: 144, av1: true)?.id == "360-avc1")
    }
}

struct PreferenceTests {
    /// Unknown and missing values keep the defaults.
    @Test func readsSettings() {
        let values = Preferences(values: ["player_speed": "9", "sponsorblock_enabled": "1", "sponsorblock_categories": #"["intro"]"#, "player_speed_options": #"["3"]"#, "player_cc_lang": "profile", "language": "de"])
        #expect(values.speed == 4 && values.skipCategories == ["intro"] && values.speeds.last == 3 && values.captionLanguage == "de")
        #expect(Preferences().startsOnOpen && !Preferences().captionsOn && Preferences().skipCategories.isEmpty)
    }
}

struct LinkTests {
    /// Every usual form names the same video.
    @Test(arguments: ["https://www.youtube.com/watch?v=aqz-KE-bpKQ", "https://youtu.be/aqz-KE-bpKQ", "https://youtube.com/shorts/aqz-KE-bpKQ", "giggletube://watch?v=aqz-KE-bpKQ", "ytzero://watch?v=aqz-KE-bpKQ", "https://example.com/watch/aqz-KE-bpKQ"])
    func readsLinks(text: String) { #expect(VideoLink(text)?.id == "aqz-KE-bpKQ") }

    /// Plain words and other pages stay searches.
    @Test(arguments: ["big buck bunny", "https://www.youtube.com/@NASA", "https://example.com/a/b", "file:///watch?v=aqz-KE-bpKQ"])
    func refusesOthers(text: String) { #expect(VideoLink(text) == nil) }

    /// A copied link arrives as an address or as text around it.
    @Test func readsProviders() async {
        #expect(await VideoLink.first(in: [NSItemProvider(object: NSURL(string: "https://youtu.be/aqz-KE-bpKQ")!)])?.id == "aqz-KE-bpKQ")
        #expect(await VideoLink.first(in: [NSItemProvider(object: "Look: https://youtu.be/aqz-KE-bpKQ?t=9" as NSString)])?.start == 9)
        #expect(await VideoLink.first(in: [NSItemProvider(object: "https://example.com" as NSString)]) == nil)
    }

    /// The start time may carry a unit.
    @Test func readsStart() { #expect(VideoLink("https://youtu.be/aqz-KE-bpKQ?t=90s")?.start == 90) }
}

struct DayGroupTests {
    /// Days of the last week stand alone, older videos share one group.
    @Test func splitsByDay() throws {
        let list = try ["2026-12-31T10:00:00Z", "2026-12-31T08:00:00Z", "2026-12-30T10:00:00Z", "2026-12-01T10:00:00Z", "2026-11-01T10:00:00Z"].enumerated().map {
            try video(#"{"video_id":"\#($0.offset)","published_at":"\#($0.element)"}"#)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let groups = DayGroup.split(list, byArrival: false, now: try Date("2026-12-31T12:00:00Z", strategy: .iso8601), calendar: calendar)
        #expect(groups.map(\.videos.count) == [2, 1, 2])
    }
}

struct ScreenshotTests {
    /// The template is filled and characters that files do not allow are replaced.
    @Test func namesPicture() throws {
        let item = try video(#"{"video_id":"abc","title":"A/B: C","channel_title":"Me"}"#)
        #expect(Screenshot.name("{channel}_{title}_{timestamp_ms}", video: item, position: 1.5) == "Me_A_B_ C_1500")
    }
}

struct ArrangementTests {
    /// Builds videos that are some days old.
    private func list(_ days: [Int], now: Date) throws -> [Video] {
        try days.enumerated().map {
            let date = now.addingTimeInterval(Double(-$0.element) * 86_400).formatted(.iso8601)
            return try video(#"{"video_id":"v\#($0.offset)","published_at":"\#(date)","duration":"\#($0.offset + 1):00"}"#)
        }
    }

    /// The period starts at midnight and one day means today.
    @Test func limitsPeriod() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = try Date("2026-12-31T12:00:00Z", strategy: .iso8601)
        let videos = try list([0, 1, 6, 7], now: now)
        for (days, count) in [(0, 4), (1, 1), (7, 3)] {
            let plan = Arrangement(days: days), start = plan.start(now: now, calendar: calendar)
            #expect(videos.filter { plan.includes($0, since: start) }.count == count)
        }
    }

    /// A random order keeps every video and only changes with the seed.
    @Test func shufflesByStableSeed() throws {
        let videos = try list(Array(0..<40), now: .now), plan = Arrangement(order: .random)
        let first = plan.sorted(videos, seed: 1).map(\.id)
        #expect(first == plan.sorted(videos.reversed(), seed: 1).map(\.id))
        #expect(first != plan.sorted(videos, seed: 2).map(\.id) && first != videos.map(\.id) && Set(first) == Set(videos.map(\.id)))
    }

    /// Oldest first turns the list around, the length limits it.
    @Test func sortsAndFilters() throws {
        let videos = try list(Array(0..<25), now: .now)
        #expect(Arrangement(order: .oldest).sorted(videos, seed: 0).map(\.id) == videos.reversed().map(\.id))
        #expect(videos.filter { Arrangement(length: .short).includes($0, since: nil) }.count == 3)
        #expect(videos.filter { Arrangement(length: .long).includes($0, since: nil) }.count == 5)
    }
}

struct LaterTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// Only moments ahead are offered. 2026-12-31 is a Thursday, 2027-01-02 a Saturday.
    @Test func offersUpcoming() throws {
        let morning = try Date("2026-12-31T09:00:00Z", strategy: .iso8601), night = try Date("2026-12-31T21:00:00Z", strategy: .iso8601)
        let slots = LaterSlot.upcoming(now: morning, calendar: calendar)
        #expect(slots.map(\.kind) == [.noon, .evening, .tomorrow, .tomorrowNoon, .tomorrowEvening, .weekend])
        #expect(slots.last?.date == (try Date("2027-01-02T00:00:00Z", strategy: .iso8601)))
        #expect(LaterSlot.upcoming(now: night, calendar: calendar).first?.kind == .tomorrow)
        #expect(!LaterSlot.upcoming(now: try Date("2027-01-02T09:00:00Z", strategy: .iso8601), calendar: calendar).contains { $0.kind == .weekend })
    }

    /// A free time becomes the closest earlier word of the server.
    @Test func mapsFreeTimes() throws {
        let now = try Date("2026-12-31T09:00:00Z", strategy: .iso8601)
        for (time, bucket) in [("2026-12-31T12:00:00Z", "today"), ("2026-12-31T20:00:00Z", "tonight"), ("2027-01-01T12:00:00Z", "tomorrow"), ("2027-01-05T08:00:00Z", "weekend")] {
            #expect(LaterSlot.bucket(before: try Date(time, strategy: .iso8601), now: now, calendar: calendar) == bucket)
        }
    }
}

struct SharedLinkTests {
    /// Links are found inside shared texts and survive the way into the app.
    @Test func findsAndForwards() {
        let link = VideoLink.first(in: "Watch this:\nhttps://youtu.be/aqz-KE-bpKQ?si=abc&t=90 now")
        #expect(link?.id == "aqz-KE-bpKQ" && link?.start == 90)
        #expect(link.flatMap { VideoLink($0.appURL.absoluteString) } == link)
        #expect(VideoLink.first(in: "nothing https://example.com/page here") == nil)
    }
}

struct TabBarTests {
    /// A stored bar survives unknown, double and fixed entries and never gets too long.
    @Test func readsStoredBar() {
        #expect(AppTab.decode("library,nonsense,library,home,search,planned") == [.library, .planned])
        #expect(AppTab.decode("shorts,library,planned,history,liked").count == AppTab.limit)
        #expect(AppTab.bar(AppTab.standard, showsShorts: false) == [.home, .subscriptions, .library])
        #expect(AppTab.bar("", showsShorts: true) == [.home])
    }
}

struct DiscoverTests {
    /// Builds a search result.
    private func hit(_ id: String, _ channel: String, _ duration: String? = "10:00", watched: Int = 0) throws -> Video {
        try video(#"{"video_id":"\#(id)","channel_id":"\#(channel)","duration":\#(duration.map { "\"\($0)\"" } ?? "null"),"watched":\#(watched),"external":1}"#)
    }

    @Test func dropsWordsWithoutTopic() {
        #expect(Interests.words("Why the Grease Pencil is GREAT | Blender 4.5 LIVE #293") == ["grease", "pencil", "great", "blender"])
        #expect(Interests.words("Über den Mond und 2027").contains("mond"))
    }

    /// The favorite topic comes first, together with a word from the same title, and every turn brings another one.
    @Test func buildsSearches() {
        let seeds = [Interests.Seed(text: "Blender sculpting", weight: 6), .init(text: "Blender sculpting basics", weight: 6), .init(text: "Moon rocket", weight: 3), .init(text: "Accordion music", weight: 1)]
        let first = Interests.searches(seeds, count: 1), second = Interests.searches(seeds, count: 1, turn: 2)
        #expect(Set(first[0].split(separator: " ")) == ["blender", "sculpting"])
        #expect(first != second)
        #expect(Interests.searches(seeds, count: 3).count == 3)
        #expect(Interests.searches([], count: 3).isEmpty)
    }

    /// Followed channels, known videos, Shorts and live streams stay out, and no channel takes over the page.
    @Test func picksUnknownVideos() throws {
        let lists = [
            [try hit("a", "one"), try hit("b", "one"), try hit("c", "one"), try hit("d", "followed")],
            [try hit("e", "two"), try hit("a", "one"), try hit("f", "two", "0:40"), try hit("g", "two", nil), try hit("h", "three", watched: 1), try hit("i", "three")],
        ]
        #expect(Discover.pick(lists, followed: ["followed"], known: ["i"], perChannel: 2).map(\.id) == ["a", "e", "b"])
    }
}

struct AppInfoTests {
    /// The page about the app names a version, and the notice names the license and its owner.
    @Test @MainActor func namesVersionAndLicense() {
        #expect(AppInfo.version.wholeMatch(of: /\d+\.\d+\.\d+ \(\d+\)/) != nil)
        #expect(AppInfo.notice.contains(AppInfo.developer) && AppInfo.notice.contains("WITHOUT ANY WARRANTY"))
    }
}

struct UpNextTests {
    /// The list goes on behind the open video and starts over at its end.
    @Test func goesOnInTheList() throws {
        let list = try ["a", "b", "c", "d", "e"].map { try video(#"{"video_id":"\#($0)","watched":\#($0 == "d" ? 1 : 0)}"#) }
        #expect(UpNext.line(list, after: "b", opened: ["b"]).map(\.id) == ["c", "e", "a"])
        #expect(UpNext.line(list, after: "x", opened: ["a"]).map(\.id) == ["b", "c", "e"])
        #expect(UpNext.line([], after: "x", opened: []).isEmpty)
    }

    /// Both lists take turns, the open video decides who begins, and nothing comes twice.
    @Test func mixesTwoLists() throws {
        /// Builds videos with these ids.
        func list(_ ids: String) throws -> [Video] { try ids.map { try video(#"{"video_id":"\#($0)"}"#) } }
        /// Joins the ids of a mixed list.
        func ids(_ first: String, _ second: String, _ startsWithSecond: Bool) throws -> String { UpNext.mixed(try list(first), try list(second), startsWithSecond: startsWithSecond).map(\.id).joined() }
        #expect(try ids("abcd", "xy", true) == "xaybcd")
        #expect(try ids("abcd", "xy", false) == "axbycd")
        #expect(try ids("ab", "", true) == "ab")
        #expect(try ids("ab", "ba", false) == "ab")
    }

    @Test func readsOrder() throws {
        // A name of its own for every run, because the system may still hold values of the last one.
        let name = "up-next-tests-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(UpNext.arrangement(defaults) == Arrangement())
        defaults.set("oldest", forKey: "feedOrder")
        defaults.set(7, forKey: "feedDays")
        #expect(UpNext.arrangement(defaults) == Arrangement(order: .oldest, days: 7))
        defaults.set("newest", forKey: UpNext.Order.key)
        #expect(UpNext.arrangement(defaults) == Arrangement())
    }
}

struct HeldFeedTests {
    /// Builds videos with these ids.
    private func list(_ ids: String) throws -> [Video] { try ids.map { try video(#"{"video_id":"\#($0)"}"#) } }

    /// New videos wait, older ones follow, and what the server dropped stays on the screen.
    @Test(arguments: [("cde", "abcdefg", "cdefg", true), ("cde", "cdefg", "cdefg", false), ("cde", "cefg", "cdefg", false), ("cde", "ab", "cde", true), ("cde", "", "cde", false)])
    func keepsShownVideos(shown: String, latest: String, expected: String, waits: Bool) throws {
        let held = VideoPager.hold(try list(shown), latest: try list(latest), isRandom: false)
        #expect(held.videos.map(\.id).joined() == expected && held.hasArrivals == waits)
    }

    /// In a random list the rest follows, nothing waits.
    @Test func continuesRandomList() throws {
        let held = VideoPager.hold(try list("ca"), latest: try list("abcd"), isRandom: true)
        #expect(held.videos.map(\.id).joined() == "cabd" && !held.hasArrivals)
    }
}

struct SearchHitTests {
    /// The rounded age of a hit becomes a date, an unknown unit does not.
    @Test func readsAge() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(SearchHit.Age(value: 4, unit: "hour").date(before: now) == now.addingTimeInterval(-14_400))
        #expect(SearchHit.Age(value: 1, unit: "era").date(before: now) == nil)
        let hit = try JSONDecoder().decode(SearchHit.self, from: Data(#"{"videoId":"a","title":"T","thumbnail":"","channelId":"","channelTitle":"","published":{"value":2,"unit":"day"}}"#.utf8))
        #expect(Video(hit).publishedAt != nil)
    }
}

struct CreatorTests {
    /// The channel that published the video stands first, whatever the order of the answer.
    @Test func putsOwnerFirst() throws {
        let json = #"{"creators":[{"channelId":"b","title":"B","avatar":null,"subscriberCount":"","handle":"@b","isOwner":false},{"channelId":"a","title":"A","isOwner":true}]}"#
        let channels = try JSONDecoder().decode(APIClient.Creators.self, from: Data(json.utf8)).channels
        #expect(channels.map(\.id) == ["a", "b"] && channels[1].handle == "@b")
    }
}

struct OddCreatorTests {
    /// Fields of another type or without a value cost nobody their place.
    @Test func keepsEveryone() throws {
        let json = #"{"creators":[{"channelId":"a","title":"A","subscriberCount":12,"isOwner":1},{"channelId":"b","title":null,"handle":"@b","isOwner":0}]}"#
        let channels = try JSONDecoder().decode(APIClient.Creators.self, from: Data(json.utf8)).channels
        #expect(channels.map(\.title) == ["A", "@b"])
    }
}

struct CollaborationTests {
    /// One channel needs no credit, two are both named, more are counted.
    @Test @MainActor func creditsChannels() {
        let channels = ["A", "B", "C"].map { Channel(id: $0, title: $0, thumbnail: nil) }
        #expect(Collaborations.credit(for: Array(channels.prefix(1))) == nil)
        #expect(Collaborations.credit(for: Array(channels.prefix(2)))?.contains("B") == true)
        #expect(Collaborations.credit(for: channels)?.contains("2") == true)
    }
}

struct CreditTests {
    /// Only a hit without the id of a channel stands for a collaboration.
    @Test(arguments: [("", "A and 2 more", "A and 2 more"), ("UC1", "A", nil), ("", "", nil)] as [(String, String, String?)])
    func namesCollaboration(channel: String, title: String, expected: String?) throws {
        let json = #"{"videoId":"v","title":"T","thumbnail":"","channelId":"\#(channel)","channelTitle":"\#(title)"}"#
        #expect(Video(try JSONDecoder().decode(SearchHit.self, from: Data(json.utf8))).collaborationCredit == expected)
    }
}

struct EndCardTests {
    /// The cards belong to the last ten seconds and never to a very short video.
    @Test(arguments: [(589.0, 600.0, false), (590.0, 600.0, true), (600.0, 600.0, false), (18.0, 20.0, false), (0.0, 0.0, false)])
    func appearAtTheEnd(time: Double, duration: Double, expected: Bool) { #expect(EndCards.isDue(at: time, of: duration) == expected) }
}

struct PlayQueueTests {
    /// Play next moves a waiting video to the front, adding it again changes nothing.
    @Test func ordersVideos() throws {
        var queue = PlayQueue()
        for id in ["a", "b", "c", "a"] { queue.append(try video(#"{"video_id":"\#(id)"}"#)) }
        #expect(queue.videos.map(\.id) == ["a", "b", "c"])
        queue.putFirst(try video(#"{"video_id":"c"}"#))
        #expect(queue.videos.map(\.id) == ["c", "a", "b"])
        queue.remove("a")
        #expect(queue.videos.map(\.id) == ["c", "b"] && !queue.contains("a"))
    }

    /// Only a new video leaves a choice, and only while others wait.
    @Test func asksWhileVideosWait() throws {
        var queue = PlayQueue()
        let new = try video(#"{"video_id":"n"}"#), waiting = try video(#"{"video_id":"w"}"#)
        #expect(!queue.leavesChoice(for: new, open: nil))
        queue.append(waiting)
        #expect(queue.leavesChoice(for: new, open: "o") && !queue.leavesChoice(for: waiting, open: "o") && !queue.leavesChoice(for: new, open: "n"))
    }
}

struct HiddenTests {
    /// A hidden channel takes all its videos with it until it is allowed again.
    @Test @MainActor func hidesVideosAndChannels() throws {
        let discover = Discover()
        let first = try video(#"{"video_id":"a","channel_id":"x"}"#), second = try video(#"{"video_id":"b","channel_id":"x"}"#)
        discover.hide(first)
        #expect(discover.isHidden(first) && !discover.isHidden(second))
        discover.hideChannel("x", title: "X")
        #expect(discover.isHidden(second) && discover.hiddenChannels.map(\.title) == ["X"])
        discover.showChannel("x")
        #expect(discover.isHidden(first) && !discover.isHidden(second) && discover.hiddenChannels.isEmpty)
    }
}

struct CommentTests {
    /// Answers to answers belong to the thread too.
    @Test func collectsNestedReplies() throws {
        let list = try [("a", "root"), ("a.1", "a"), ("a.2", "a.1"), ("a.3", "a.2"), ("b", "root")].map {
            try JSONDecoder().decode(GiggleTube.Comment.self, from: Data(#"{"id":"\#($0.0)","parent":"\#($0.1)","text":"t","author":"a"}"#.utf8))
        }
        let threads = CommentLoader.threads(list)
        #expect(threads["root"]?.map(\.id) == ["a", "b"] && threads["a"]?.map(\.id) == ["a.1", "a.2", "a.3"] && threads.count == 2)
    }

    /// A longer list keeps the known order and adds the rest behind it.
    @Test func mergesSteps() throws {
        /// Builds comments with the given ids.
        func list(_ ids: [String], likes: Int) throws -> [GiggleTube.Comment] {
            try ids.map { try JSONDecoder().decode(GiggleTube.Comment.self, from: Data(#"{"id":"\#($0)","text":"t","author":"a","likeCount":\#(likes)}"#.utf8)) }
        }
        let merged = CommentLoader.merge(try list(["a", "b"], likes: 1), try list(["b", "c", "a"], likes: 2))
        #expect(merged.map(\.id) == ["a", "b", "c"] && merged.allSatisfy { $0.likeCount == 2 })
    }
}

struct LeavingTests {
    /// The two switches of older versions still count until the user chooses.
    @Test func takesOverOldSwitches() throws {
        let name = "leaving-tests", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.removePersistentDomain(forName: name)
        #expect(LeavingAction.current(defaults) == .picture)
        defaults.set(false, forKey: "startsPictureInPicture")
        #expect(LeavingAction.current(defaults) == .sound)
        defaults.set(false, forKey: "playsInBackground")
        #expect(LeavingAction.current(defaults) == .pause)
        defaults.set("sound", forKey: LeavingAction.key)
        #expect(LeavingAction.current(defaults) == .sound)
    }
}

struct StoredVideoTests {
    /// A stored video must read like a fresh one, because the feed and the downloads depend on it.
    @Test func survivesStorage() throws {
        let original = try video(#"{"video_id":"abc","title":"T","published_at":"2026-12-31 18:00:31","duration":"1:04","is_short":1,"watched":1,"status":"queued","bucket":"tonight","views":12,"watch_position":30.5,"watch_duration":64}"#)
        let copy = try JSONDecoder().decode(Video.self, from: JSONEncoder().encode(original))
        #expect(copy == original)
    }

    /// What was stored comes back, and clearing the folder forgets it.
    @Test func keepsFiles() {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        LocalStore.save(["a": "1"], "settings", in: folder)
        #expect(LocalStore.load([String: String].self, "settings", in: folder) == ["a": "1"])
        #expect(LocalStore.load([Int].self, "settings", in: folder) == nil)
        try? FileManager.default.removeItem(at: folder)
    }
}

struct DownloadTests {
    /// Reads one answer of the server.
    private func state(_ json: String) throws -> ServerDownload { try JSONDecoder().decode(ServerDownload.self, from: Data(json.utf8)) }

    /// Only a state that is neither waiting, loading nor finished is a failure.
    @Test func readsServerState() throws {
        #expect(try state(#"{"download":null,"progress":null}"#).failure == nil)
        #expect(try state(#"{"download":{"status":"downloading"},"progress":{"percent":6.7}}"#).failure == nil)
        #expect(try state(#"{"download":{"status":"done"}}"#).isDone)
        #expect(try state(#"{"download":{"status":"error","error":"blocked"}}"#).failure == "blocked")
    }

    /// An entry without its file is dropped, an unfinished one stays.
    @Test @MainActor func dropsLostFiles() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        var done = Download(video: try video(#"{"video_id":"lost"}"#))
        done.stage = .done
        LocalStore.save([done, Download(video: try video(#"{"video_id":"open"}"#))], "index", in: folder)
        let downloads = Downloads(folder: folder)
        #expect(downloads.items.map(\.id) == ["open"])
        #expect(downloads.playable("open") == nil)
        try? FileManager.default.removeItem(at: folder)
    }
}

struct ChannelTests {
    /// Empty parts are left out. Posts stay, because they may only be switched off.
    @Test func listsParts() {
        #expect(ChannelTab.visible(shorts: false, live: false, playlists: false, about: false) == [.overview, .videos, .posts])
        #expect(ChannelTab.visible(shorts: true, live: true, playlists: true, about: true) == ChannelTab.allCases)
    }

    /// Posts carry pictures, polls or videos.
    @Test func readsPosts() throws {
        let json = #"{"id":"p","text":"Hi https://youtu.be/aqz-KE-bpKQ","publishedText":"now","likeCount":"5","images":[],"attachment":{"type":"poll","id":null,"title":"","thumbnail":null,"choices":[{"text":"Yes","votes":null}]},"url":"https://www.youtube.com/post/p","localVideo":null}"#
        let post = try JSONDecoder().decode(ChannelPost.self, from: Data(json.utf8))
        #expect(post.attachment?.choices?.first?.text == "Yes")
        #expect(PostCard.linked(post.text).runs.compactMap(\.link).first?.absoluteString == "giggletube://watch?v=aqz-KE-bpKQ")
    }
}

struct FlightTests {
    /// A growing picture keeps the corner it grows from.
    @Test func growsFromItsCorner() {
        let page = CGRect(x: 0, y: 24, width: 800, height: 450), lift = Lift.grown(page, by: 0.13, from: .bottomLeading)
        #expect(abs(page.midX + lift.offset.width - page.width * lift.scale / 2 - page.minX) < 0.001)
        #expect(abs(page.midY + lift.offset.height + page.height * lift.scale / 2 - page.maxY) < 0.001)
        #expect(Lift.grown(page, by: 0, from: .bottom) == Lift())
    }

    /// When a phone turns, the picture must not move on the screen at first.
    @Test func liftHoldsThePicture() {
        let page = CGRect(x: 0, y: 62, width: 402, height: 226), full = CGRect(x: 79.5, y: 0, width: 715, height: 402)
        let pulled = Lift(scale: 1.2, offset: CGSize(width: 0, height: 60)), held = pulled.held(from: page, to: full)
        #expect(abs(full.height * held.scale - page.height * 1.2) < 0.001)
        #expect(abs(full.midX + held.offset.width - page.midX) < 0.001)
        #expect(abs(full.midY + held.offset.height - page.midY - 60) < 0.001)
        #expect(Lift().held(from: page, to: page) == Lift())
    }

    /// The picture must arrive exactly where the small player takes over, otherwise it jumps.
    @Test(arguments: [16.0 / 9, 1.0, 9.0 / 16]) @MainActor func arrivesInTheCorner(aspect: Double) {
        let area = CGSize(width: 402, height: 780)
        let full = CGSize(width: 402, height: min(429, 402 / min(aspect, 16 / 9)))
        for corner in [Corner.topLeading, .topTrailing, .bottomLeading, .bottomTrailing] {
            let target = FloatingPlayer.frame(in: area, width: 210, aspect: aspect, corner: corner)
            let end = Flight(from: full, to: target, progress: 1)
            #expect(abs(full.height * end.scale - target.height) < 0.01)
            #expect(abs(end.visible.width * end.scale - target.width) < 0.01)
            #expect(abs(end.offset.width + full.width * end.scale / 2 - target.midX) < 0.01)
            #expect(abs(end.offset.height + full.height * end.scale / 2 - target.midY) < 0.01)
            let start = Flight(from: full, to: target, progress: 0)
            #expect(start.scale == 1 && start.offset == .zero && start.visible == full)
        }
    }
}

struct ProfileTests {
    /// The server writes the names of these fields with underscores.
    @Test func readsProfile() throws {
        let text = ##"{"id":1,"name":"Default","active":true,"has_pin":true,"avatar":"","avatar_color":"#f2293a"}"##
        let profile = try JSONDecoder().decode(Profile.self, from: Data(text.utf8))
        #expect(profile.hasPin == true && profile.avatarColor == "#f2293a")
        #expect(try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(profile)) == profile)
    }
}

struct AccentTests {
    /// A chosen color survives storing, and dark ones become visible.
    @Test func keepsColors() {
        #expect(Accent.hex(Accent.color("#3d8bff", server: nil)) == "#3d8bff")
        #expect(Accent.hex(Accent.color(Accent.server, server: "#0a5fff")) == "#0a5fff")
        #expect(Accent.hex(Accent.color("#000000", server: nil)) == "#999999")
    }
}

struct AppIconTests {
    /// Every icon has a name of its own that leads back to it, and is part of the app.
    @Test func namesIcons() {
        let icons = AppIcon.Shape.allCases.flatMap { shape in AppIcon.colors.map { AppIcon(shape: shape, color: $0) } }
        #expect(icons.allSatisfy { AppIcon.named($0.name) == $0 })
        let info = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let bundled = Set((info?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]).keys)
        #expect(bundled == Set(icons.compactMap(\.name)))
    }
}

struct PagingTests {
    /// Entries that left the listing pull the next page forward, so nothing in between is skipped.
    @Test func followsDroppedEntries() {
        #expect(VideoPager.next(after: 0, dropped: 0, size: 50) == 1)
        #expect(VideoPager.next(after: 0, dropped: 1, size: 50) == 0)
        #expect(VideoPager.next(after: 2, dropped: 50, size: 50) == 2)
        #expect(VideoPager.next(after: 2, dropped: 60, size: 50) == 1)
        #expect(VideoPager.next(after: 0, dropped: 80, size: 50) == 0)
    }
}

struct SettingsSyncTests {
    /// Shortens the texts of a comparison.
    private func text(_ values: [String: NSObject]) -> [String: String] { values.compactMapValues { $0 as? String } }

    /// The first device sends everything, the second one joins it and adds only what is missing.
    @Test func joins() {
        let first = SettingsSync.merge(local: ["a": "1" as NSString], remote: [:], base: nil)
        #expect(text(first.outgoing) == ["a": "1"] && first.incoming.isEmpty)
        let second = SettingsSync.merge(local: ["a": "2" as NSString, "b": "3" as NSString], remote: ["a": "1" as NSString], base: nil)
        #expect(text(second.incoming) == ["a": "1"] && text(second.outgoing) == ["b": "3"])
        #expect(text(second.base) == ["a": "1", "b": "3"])
    }

    /// Later only changes count, and the device in use wins when both sides changed the same setting.
    @Test func followsChanges() {
        let base: [String: NSObject] = ["a": "1" as NSString, "b": "1" as NSString, "c": "1" as NSString]
        let result = SettingsSync.merge(local: ["a": "2" as NSString, "b": "1" as NSString, "c": "2" as NSString], remote: ["a": "1" as NSString, "b": "3" as NSString, "c": "3" as NSString], base: base)
        #expect(text(result.outgoing) == ["a": "2", "c": "2"] && text(result.incoming) == ["b": "3"])
        #expect(text(result.base) == ["a": "2", "b": "3", "c": "2"])
    }
}
