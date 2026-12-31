import SwiftUI

/// Titles and pictures without clickbait, chosen by the DeArrow community and looked up by the server.
@Observable
final class Branding {
    @Observable
    final class Entry {
        fileprivate(set) var title: String?
        fileprivate(set) var thumbnail: String?
    }

    /// Changes when everything has to be looked up again.
    private(set) var generation = 0
    @ObservationIgnored private var entries: [String: Entry] = [:]
    @ObservationIgnored private var requested: Set<String> = []

    /// Returns the entry of a video. It fills once the server has answered.
    func entry(_ id: String) -> Entry {
        if let entry = entries[id] { return entry }
        let entry = Entry()
        entries[id] = entry
        return entry
    }

    /// Asks the server once per video.
    func load(_ id: String, session: Session) async {
        guard session.preferences.usesDeArrow, let api = session.api, requested.insert(id).inserted else { return }
        let entry = entry(id)
        guard let found = try? await api.branding(id) else {
            requested.remove(id)
            return
        }
        entry.title = found.title
        // The picture service has no still for every video. The original stays until one has arrived.
        if let picture = found.thumbnail, await ImageLoader.shared.image(picture, api: api, strict: true) != nil { entry.thumbnail = picture }
    }

    /// Forgets everything, after the setting or the profile has changed.
    func reset() {
        entries = [:]
        requested = []
        generation += 1
    }
}

/// The title of a video, replaced when DeArrow knows a better one.
struct VideoTitle: View {
    @Environment(Session.self) private var session
    @Environment(Branding.self) private var branding
    let video: Video

    var body: some View {
        // Reading the generation makes the view look again after a reset.
        let generation = branding.generation
        Text(branding.entry(video.id).title ?? video.title)
            .task(id: "\(video.id) \(generation)") { await branding.load(video.id, session: session) }
    }
}
