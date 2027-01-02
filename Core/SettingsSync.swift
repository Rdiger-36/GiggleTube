import SwiftUI

/// Carries the settings of this device to the other devices of the same person through their iCloud account.
/// Settings of the profile are not part of it, because the server already shares them.
@Observable
final class SettingsSync {
    static let automaticKey = "syncsSettings"
    private static let baseKey = "syncedSettings"
    private static let iconKey = "appIcon"
    private static let dateKey = "syncedAt"

    /// Everything that can be set on a device. The address of the server, the sign-in, searches and window sizes stay where they are,
    /// and reminders need a permission of their own on every device.
    static let keys = [
        "autoplay", QualityPreference.wifi, QualityPreference.mobile, LeavingAction.key, "tabBar",
        DeviceSetting.fillsShorts, DeviceSetting.dropsSeenShorts, DeviceSetting.swipesTabs, DeviceSetting.showsStarted, DeviceSetting.showsPlanned, DeviceSetting.jumpSeconds,
        DeviceSetting.accent, DeviceSetting.redTimeline, DeviceSetting.findsForeignChannels, DeviceSetting.readsForeignChannels, DeviceSetting.offersCopiedLinks, DeviceSetting.showsRemaining, DeviceSetting.discovers, DeviceSetting.showsEndCards, DeviceSetting.asksWithQueue,
        UpNext.Source.key, UpNext.Order.key,
        Downloads.cellularKey, Downloads.cleanKey,
    ] + [Arrangement.Scope.feed, .shorts].flatMap { scope in ["Order", "Days", "Length"].map { scope.rawValue + $0 } }

    private(set) var date = UserDefaults.standard.object(forKey: dateKey) as? Date
    /// Why the last attempt did not work.
    private(set) var failure: String?
    /// Called after settings of another device have arrived.
    @ObservationIgnored var applied: () -> Void = {}

    @ObservationIgnored private let cloud = NSUbiquitousKeyValueStore.default
    @ObservationIgnored private var news: Task<Void, Never>?

    /// Follows what other devices send.
    func start() {
        guard news == nil else { return }
        news = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: NSUbiquitousKeyValueStore.didChangeExternallyNotification).map({ _ in true }) {
                self?.syncIfAutomatic()
            }
        }
        syncIfAutomatic()
    }

    /// Syncs when the user wants it to happen by itself.
    func syncIfAutomatic() { if UserDefaults.standard.bool(forKey: Self.automaticKey) { sync() } }

    /// Sends what was changed here and takes over what was changed elsewhere.
    func sync() {
        guard cloud.synchronize() else {
            failure = String(localized: "iCloud is not available. Check whether you are signed in on this device.")
            return
        }
        failure = nil
        let defaults = UserDefaults.standard
        var local = Self.values { defaults.object(forKey: $0) }
        #if os(iOS)
        local[Self.iconKey] = (UIApplication.shared.alternateIconName ?? "") as NSString
        #endif
        let base = defaults.dictionary(forKey: Self.baseKey)?.compactMapValues { $0 as? NSObject }
        let merged = Self.merge(local: local, remote: Self.values(cloud.object(forKey:)), base: base)
        for (key, value) in merged.incoming where key != Self.iconKey { defaults.set(value, forKey: key) }
        for (key, value) in merged.outgoing { cloud.set(value, forKey: key) }
        defaults.set(merged.base, forKey: Self.baseKey)
        cloud.synchronize()
        date = .now
        defaults.set(date, forKey: Self.dateKey)
        #if os(iOS)
        if let icon = merged.incoming[Self.iconKey] as? String { Task { try? await UIApplication.shared.setAlternateIconName(icon.isEmpty ? nil : icon) } }
        #endif
        if !merged.incoming.isEmpty { applied() }
    }

    /// Reads all settings from one place.
    private static func values(_ read: (String) -> Any?) -> [String: NSObject] {
        Dictionary(uniqueKeysWithValues: (keys + [iconKey]).compactMap { key in (read(key) as? NSObject).map { (key, $0) } })
    }

    /// Compares both sides with what they agreed on last time. A setting that was changed here is sent, one that was only changed elsewhere is taken over.
    /// On the first time there is nothing to compare with, so a device joins the settings that are already there.
    nonisolated static func merge(local: [String: NSObject], remote: [String: NSObject], base: [String: NSObject]?) -> (incoming: [String: NSObject], outgoing: [String: NSObject], base: [String: NSObject]) {
        var incoming: [String: NSObject] = [:], outgoing: [String: NSObject] = [:]
        for key in Set(local.keys).union(remote.keys) where local[key] != remote[key] {
            // A setting this device has never touched says nothing about what the user wants.
            let isChangedHere = local[key] != nil && (base.map { $0[key] != local[key] } ?? false)
            if let value = remote[key], !isChangedHere { incoming[key] = value } else if let value = local[key] { outgoing[key] = value }
        }
        let agreed = remote.merging(local) { $1 }.merging(incoming) { $1 }
        return (incoming, outgoing, agreed)
    }
}

/// The button and the switch for the settings.
struct SyncSection: View {
    @Environment(SettingsSync.self) private var sync
    @AppStorage(SettingsSync.automaticKey) private var isAutomatic = false

    var body: some View {
        Section {
            Button("Sync settings now", systemImage: "arrow.triangle.2.circlepath") { sync.sync() }
            Toggle(isOn: $isAutomatic) { Text("Sync automatically").foregroundStyle(Color.primary) }
                .onChange(of: isAutomatic) { sync.syncIfAutomatic() }
            if let failure = sync.failure { Text(failure).foregroundStyle(.red) } else if let date = sync.date {
                LabeledContent("Last synced", value: date.formatted(date: .abbreviated, time: .shortened))
            }
        } header: {
            #if os(tvOS)
            Text("Sync between your devices")
            #endif
        } footer: {
            Text("Carries the settings of this app over your iCloud account to your iPhone, iPad and Apple TV. Settings of your profile are shared by your server anyway. Server address and sign-in are not included.")
        }
    }
}
