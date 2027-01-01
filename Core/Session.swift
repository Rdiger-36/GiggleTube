import Foundation
import Observation

/// What is stored after pairing.
nonisolated struct StoredSession: Codable, Sendable {
    var url: URL
    var token: String
}

/// The connection to the server and everything that belongs to the active profile.
@Observable
final class Session {
    private(set) var api: APIClient?
    private(set) var settings: [String: String] = [:]
    private(set) var profile: Profile?
    /// Changes with the profile, so views can throw away what they loaded before.
    private(set) var generation = 0
    /// Changes when a stored setting may have changed what the lists contain.
    private(set) var listRevision = 0
    private(set) var isAdmin = false
    /// The areas the profile may change, nil while unknown.
    private(set) var permissions: Set<String>?
    /// Why the last change was not stored.
    var settingsFailure: String?
    @ObservationIgnored private var writing: Task<Void, Never>?

    var preferences: Preferences { Preferences(values: settings) }

    /// Restores the paired session. Debug builds also take one from the launch arguments.
    init() {
        #if DEBUG
        let defaults = UserDefaults.standard
        // Shows the page for connecting without giving up the stored session.
        if defaults.bool(forKey: "unpaired") { return }
        if let text = defaults.string(forKey: "instance"), let url = InstanceURL.normalize(text), let token = defaults.string(forKey: "token") {
            api = APIClient(base: url, token: token)
            restore()
            return
        }
        #endif
        if let data = Keychain.load(), let stored = try? JSONDecoder().decode(StoredSession.self, from: data) {
            api = APIClient(base: stored.url, token: stored.token)
            restore()
        }
    }

    /// Takes the profile and settings of the last start until the server has answered, or for good without a connection.
    private func restore() {
        settings = LocalStore.load([String: String].self, "settings") ?? [:]
        profile = LocalStore.load(Profile.self, "profile")
    }

    /// Stores a freshly paired session and starts using it.
    func connect(url: URL, token: String) {
        Keychain.save(try? JSONEncoder().encode(StoredSession(url: url, token: token)))
        LocalStore.clear()
        api = APIClient(base: url, token: token)
        generation += 1
    }

    /// Ends the session here, and on the server when it can be reached.
    func disconnect() {
        let old = api
        Keychain.save(nil)
        LocalStore.clear()
        api = nil
        profile = nil
        settings = [:]
        permissions = nil
        isAdmin = false
        generation += 1
        Task { try? await old?.logout() }
    }

    /// Loads the profile and its settings.
    func refresh() async {
        guard let api else { return }
        async let profiles = api.profiles()
        async let values = api.settings()
        async let admin = api.isAdmin()
        async let allowed = api.permissions()
        if let list = try? await profiles {
            profile = list.first(where: \.active)
            if let profile { LocalStore.save(profile, "profile") }
        }
        if let values = try? await values {
            settings = values
            LocalStore.save(values, "settings")
        }
        isAdmin = (try? await admin) ?? false
        permissions = (try? await allowed).map(Set.init)
    }

    /// Switches to another profile and reloads everything.
    func switchProfile(_ target: Profile, pin: String?) async throws {
        // A change that is still on its way belongs to the profile it was made in.
        await writing?.value
        try await api?.switchProfile(target.id, pin: pin)
        LocalStore.clear()
        await refresh()
        generation += 1
    }

    /// Tells whether the profile may change an area. Unknown rights are left to the server.
    func allows(_ area: String) -> Bool { permissions?.contains(area) ?? true }

    /// Changes settings at once and stores them on the server, one request after the other.
    func set(_ changes: [String: String]) {
        guard let api else { return }
        let before = settings
        settings.merge(changes) { $1 }
        let previous = writing
        writing = Task {
            await previous?.value
            do {
                try await api.updateSettings(changes)
                if changes.keys.contains(where: Self.changesLists) { listRevision += 1 }
            } catch {
                // Only what still shows the refused value goes back.
                for (key, value) in changes where settings[key] == value { settings[key] = before[key] }
                settingsFailure = error.localizedDescription
            }
        }
    }

    /// Tells whether a setting has an influence on what the feed contains.
    private static func changesLists(_ key: String) -> Bool {
        ["feed_", "hide_", "show_shorts", "keep_watched", "video_title", "youtube_title"].contains { key.hasPrefix($0) }
    }

    /// Notes that something outside of the settings changed the lists, for example a filter rule.
    func listsChanged() { listRevision += 1 }
}
