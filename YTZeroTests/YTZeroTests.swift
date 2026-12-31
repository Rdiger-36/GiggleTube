import Foundation
import Testing
@testable import YTZero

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
}

struct FloatingPlayerTests {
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
        #expect(AppTab.home.neighbour(-1) == nil && AppTab.home.neighbour(1) == .shorts && AppTab.search.neighbour(1) == nil)
    }
}
