import SwiftUI

/// The profiles and one entry for each topic.
struct SettingsView: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var profiles: [Profile] = []
    @State private var locked: Profile?
    @State private var pin = ""
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    ForEach(profiles) { profile in
                        Button { select(profile) } label: {
                            HStack(spacing: 12) {
                                ProfileAvatar(profile: profile, size: 32)
                                Text(profile.name)
                                if profile.hasPin == true { Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary) }
                                Spacer()
                                if profile.active { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }
                        .foregroundStyle(.primary).disabled(profile.active)
                    }
                    if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
                }
                Section {
                    page("Home", "house") { HomeSettings() }
                    page("Shorts", "bolt") { ShortsSettings() }
                    page("Tab bar", "dock.rectangle") { TabBarSettings() }
                    page("Appearance", "paintbrush") { AppearanceSettings() }
                } header: { Text("Display") }
                Section("Player") {
                    page("Playback", "play.rectangle") { PlaybackPage() }
                    page("Quality", "sparkles.tv") { QualitySettings() }
                    page("Captions", "captions.bubble") { CaptionSettings() }
                    page("SponsorBlock", "forward.end") { SponsorBlockSettings() }
                    page("Video page and comments", "text.bubble") { VideoPageSettings() }
                }
                Section {
                    page("Discover", "sparkles") { DiscoverSettings() }
                    page("Search", "magnifyingglass") { SearchSettings() }
                    page("Filters", "line.3.horizontal.decrease.circle") { FilterSettings() }
                    page("Downloads", "arrow.down.circle") { DownloadSettings() }
                    page("Reminders", "bell") { ReminderSettings() }
                    page("YouTube links", "link") { LinkSettings() }
                    page("Plugins", "puzzlepiece.extension") { PluginList() }
                } header: { Text("Content and links") } footer: {
                    Text("Headings with \(Image(systemName: "iphone")) only concern this device. Everything else belongs to your profile and also changes the web interface.")
                }
                Section("Connection") {
                    page("Sync", "arrow.triangle.2.circlepath") { SyncPage() }
                    page("Server", "server.rack") { ServerPage() }
                }
                Section { page("About GiggleTube", "info.circle") { AboutView() } }
            }
            // A video from the list of downloads would play behind this sheet.
            .onChange(of: player.isExpanded) { _, expanded in if expanded { dismiss() } }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task {
                profiles = (try? await session.api?.profiles()) ?? []
            }
            .alert("Not saved", isPresented: Binding(get: { session.settingsFailure != nil }, set: { if !$0 { session.settingsFailure = nil } })) {
                Button("OK") {}
            } message: { Text(session.settingsFailure ?? "") }
            .alert("Enter PIN", isPresented: Binding(get: { locked != nil }, set: { if !$0 { locked = nil } })) {
                SecureField("PIN", text: $pin).keyboardType(.numberPad)
                Button("Cancel", role: .cancel) { pin = "" }
                Button("Switch") { if let locked { change(to: locked, pin: pin) }; pin = "" }
            }
        }
    }

    /// One entry that leads to a page.
    private func page(_ title: LocalizedStringKey, _ symbol: String, @ViewBuilder destination: () -> some View) -> some View {
        NavigationLink(destination: destination) { Label(title, systemImage: symbol) }
    }

    /// Switches right away, or asks for the PIN first.
    private func select(_ profile: Profile) {
        if profile.hasPin == true { locked = profile } else { change(to: profile, pin: nil) }
    }

    /// Switches the profile.
    private func change(to profile: Profile, pin: String?) {
        Task {
            do {
                player.close()
                try await session.switchProfile(profile, pin: pin)
                dismiss()
            } catch { failure = error.localizedDescription }
        }
    }
}

/// Carries the settings of the app to other devices.
struct SyncPage: View {
    var body: some View { Form { SyncSection() }.navigationTitle("Sync").navigationBarTitleDisplayMode(.inline) }
}

/// The server behind the app and the way to leave it.
struct ServerPage: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @Environment(Downloads.self) private var downloads
    @State private var version: String?
    @State private var confirmsLogout = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Address", value: session.api?.base.absoluteString ?? "")
                if let version { LabeledContent("Version", value: version) }
                if let url = session.api?.base.appending(path: "settings") { Link("All settings in the browser", destination: url) }
            }
            Section { Button("Disconnect", role: .destructive) { confirmsLogout = true } }
        }
        .navigationTitle("Server").navigationBarTitleDisplayMode(.inline)
        .task { version = (try? await session.api?.version()) ?? nil }
        .confirmationDialog("Disconnect from this server?", isPresented: $confirmsLogout, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                player.close()
                downloads.removeAll()
                session.disconnect()
            }
        } message: {
            if !downloads.items.isEmpty { Text("Your downloads on this device are deleted as well.") }
        }
    }
}
