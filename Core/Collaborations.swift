import Foundation

/// Remembers who made a video together. Lists of the server only name one channel, and asking for each video would cost a request to YouTube,
/// so the names come from what the app sees anyway: search hits, Discover and opened videos.
@Observable final class Collaborations {
    static let shared = Collaborations()
    /// The name of the stored list. It lies in the folder of the profile and goes away with it.
    private static let file = "collaborations"
    /// How many names are kept. The oldest go first.
    private static let limit = 2000

    private struct Entry: Codable { var id: String; var names: String }
    private(set) var names: [String: String] = [:]
    @ObservationIgnored private var order: [String] = []

    /// Takes over the names of the profile from the last start.
    func restore() {
        let entries = LocalStore.load([Entry].self, Self.file) ?? []
        names = Dictionary(entries.map { ($0.id, $0.names) }, uniquingKeysWith: { $1 })
        order = entries.map(\.id)
    }

    /// The names behind a video, nil when it has one channel or nobody knows better.
    func credit(of video: Video) -> String? { video.collaborationCredit ?? names[video.id] }

    /// Learns from a list whose entries name everyone.
    func learn(from videos: [Video]) { add(videos.compactMap { video in video.collaborationCredit.map { (video.id, $0) } }) }

    /// Learns from the channels of an opened video.
    func learn(_ id: String, channels: [Channel]) { if let credit = Self.credit(for: channels) { add([(id, credit)]) } }

    /// Names two channels, or the first and how many follow. Nil for a single one.
    static func credit(for channels: [Channel]) -> String? {
        guard channels.count > 1 else { return nil }
        let first = channels[0].title, others = channels.count - 1
        return others == 1 ? String(localized: "\(first) and \(channels[1].title)") : String(localized: "\(first) and \(others) more")
    }

    /// Keeps new names and stores the list if it changed.
    private func add(_ new: [(id: String, names: String)]) {
        let changed = new.filter { names[$0.id] != $0.names }
        guard !changed.isEmpty else { return }
        for entry in changed {
            if names.updateValue(entry.names, forKey: entry.id) == nil { order.append(entry.id) }
        }
        for id in order.prefix(max(0, order.count - Self.limit)) { names[id] = nil }
        order = order.suffix(Self.limit)
        LocalStore.save(order.map { Entry(id: $0, names: names[$0] ?? "") }, Self.file)
    }
}
