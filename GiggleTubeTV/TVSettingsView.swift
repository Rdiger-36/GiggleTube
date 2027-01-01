import SwiftUI

/// Profile, playback and connection. Everything else is set on the phone or in the browser and counts here as well.
struct TVSettingsView: View {
    @Environment(Session.self) private var session
    @AppStorage("autoplay") private var autoplay = true
    @AppStorage(QualityPreference.wifi) private var quality = "profile"
    @AppStorage(DeviceSetting.accent) private var accent = Accent.server
    @AppStorage(Downloads.cleanKey) private var leavesServer = false
    @Environment(Downloads.self) private var downloads
    @State private var form: APIClient.DownloadForm?
    @State private var profiles: [Profile] = []
    @State private var locked: Profile?
    @State private var pin = ""
    @State private var failure: String?
    @State private var confirmsLogout = false
    @State private var version: String?
    @Environment(\.railExits) private var railExits
    @FocusState private var isAtStart: Bool

    var body: some View {
        Form {
            Section("Profile") {
                ForEach(profiles) { profile in
                    Button { if profile.hasPin == true { locked = profile } else { change(to: profile, pin: nil) } } label: {
                        HStack(spacing: 24) {
                            ProfileAvatar(profile: profile, size: 52)
                            Text(profile.name)
                            if profile.hasPin == true { Image(systemName: "lock.fill").font(.caption) }
                            Spacer()
                            if profile.active { Image(systemName: "checkmark") }
                        }
                    }
                    .disabled(profile.active)
                }
                if let failure { Text(failure).foregroundStyle(.red) }
            }
            Section("Player") {
                Picker("Quality", selection: $quality) {
                    Text("As in the profile").tag("profile")
                    ForEach(QualityPreference.resolutions, id: \.self) { Text(verbatim: "\($0)p").tag(String($0)) }
                }
                .focused($isAtStart)
                UpNextPickers()
                Toggle(isOn: $autoplay) { Text("Autoplay").foregroundStyle(Color.primary) }
                Toggle(isOn: Binding(get: { session.preferences.captionsOn }, set: { session.set(["player_cc": $0 ? "1" : "0"]) })) { Text("Captions").foregroundStyle(Color.primary) }
                Toggle(isOn: Binding(get: { session.preferences.isOn("sponsorblock_enabled") }, set: { session.set(["sponsorblock_enabled": $0 ? "1" : "0"]) })) { Text("SponsorBlock").foregroundStyle(Color.primary) }
            }
            Section {
                NavigationLink(value: TVRoute.downloads) { LabeledContent("Downloaded videos", value: downloads.size.formatted(.byteCount(style: .file))) }
                if let form {
                    Picker("Highest quality", selection: Binding(get: { form.quality }, set: { change(.init(quality: $0, isCompatible: form.isCompatible)) })) {
                        Text("Best available").tag("best")
                        ForEach(["1440", "1080", "720", "480"], id: \.self) { Text(verbatim: "\($0)p").tag($0) }
                    }
                    Toggle(isOn: Binding(get: { form.isCompatible }, set: { change(.init(quality: form.quality, isCompatible: $0)) })) { Text("Load without conversion").foregroundStyle(Color.primary) }
                }
                Toggle(isOn: $leavesServer) { Text("Delete the copy on the server afterwards").foregroundStyle(Color.primary) }
            } header: { Text("Downloads") } footer: { Text("The quality also limits what the server streams. Without conversion downloads are ready much sooner, but end at 1080p.") }
            Section("Display") {
                Picker("Accent color", selection: $accent) {
                    Text("Like the icon of the server").tag(Accent.server)
                    Text("Red").tag("")
                }
            }
            SyncSection()
            Section { NavigationLink(value: TVRoute.about) { Text("About GiggleTube") } }
            Section {
                LabeledContent("Address", value: session.api?.base.absoluteString ?? "")
                if let version { LabeledContent("Version", value: version) }
                Button("Disconnect", role: .destructive) { confirmsLogout = true }
            } header: { Text("Server") } footer: { Text("All other settings of your profile are changed on the phone or in the browser and also count here.") }
        }
        .frame(maxWidth: 1100)
        // The page is not ready for the focus in the moment it appears.
        .task(id: railExits) {
            guard railExits > 0 else { return }
            try? await Task.sleep(for: .milliseconds(150))
            isAtStart = true
        }
        .task {
            profiles = (try? await session.api?.profiles()) ?? []
            form = try? await session.api?.downloadForm()
            version = (try? await session.api?.version()) ?? nil
        }
        .alert("Not saved", isPresented: Binding(get: { session.settingsFailure != nil }, set: { if !$0 { session.settingsFailure = nil } })) { Button("OK") {} } message: { Text(session.settingsFailure ?? "") }
        .confirmationDialog("Disconnect from this server?", isPresented: $confirmsLogout, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                downloads.removeAll()
                session.disconnect()
            }
        } message: {
            if !downloads.items.isEmpty { Text("Your downloads on this device are deleted as well.") }
        }
        .alert("Enter PIN", isPresented: Binding(get: { locked != nil }, set: { if !$0 { locked = nil } })) {
            SecureField("PIN", text: $pin).keyboardType(.numberPad)
            Button("Cancel", role: .cancel) { pin = "" }
            Button("Switch") { if let locked { change(to: locked, pin: pin) }; pin = "" }
        }
    }

    /// Stores the form of downloads and takes a change back when the server refuses it.
    private func change(_ value: APIClient.DownloadForm) {
        let before = form
        form = value
        Task { do { try await session.api?.setDownloadForm(value) } catch { form = before; session.settingsFailure = error.localizedDescription } }
    }

    /// Switches the profile.
    private func change(to profile: Profile, pin: String?) {
        Task { do { try await session.switchProfile(profile, pin: pin) } catch { failure = error.localizedDescription } }
    }
}
