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

    /// Restores the paired session. Debug builds also take one from the launch arguments.
    init() {
        #if DEBUG
        let defaults = UserDefaults.standard
        if let text = defaults.string(forKey: "instance"), let url = InstanceURL.normalize(text), let token = defaults.string(forKey: "token") {
            api = APIClient(base: url, token: token)
            return
        }
        #endif
        if let data = Keychain.load(), let stored = try? JSONDecoder().decode(StoredSession.self, from: data) {
            api = APIClient(base: stored.url, token: stored.token)
        }
    }

    /// Stores a freshly paired session and starts using it.
    func connect(url: URL, token: String) {
        Keychain.save(try? JSONEncoder().encode(StoredSession(url: url, token: token)))
        api = APIClient(base: url, token: token)
        generation += 1
    }

    /// Ends the session here, and on the server when it can be reached.
    func disconnect() {
        let old = api
        Keychain.save(nil)
        api = nil
        profile = nil
        settings = [:]
        generation += 1
        Task { try? await old?.logout() }
    }

    /// Loads the profile and its settings.
    func refresh() async {
        guard let api else { return }
        async let profiles = api.profiles()
        async let values = api.settings()
        if let list = try? await profiles { profile = list.first(where: \.active) }
        if let values = try? await values { settings = values }
    }

    /// Switches to another profile and reloads everything.
    func switchProfile(_ target: Profile, pin: String?) async throws {
        try await api?.switchProfile(target.id, pin: pin)
        await refresh()
        generation += 1
    }

    /// The SponsorBlock categories the profile wants skipped, empty when switched off.
    var skipCategories: [String] {
        guard settings["sponsorblock_enabled"] == "1", let list = settings["sponsorblock_categories"] else { return [] }
        return (try? JSONDecoder().decode([String].self, from: Data(list.utf8))) ?? []
    }
}
