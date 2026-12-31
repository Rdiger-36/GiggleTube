import SwiftUI

/// Profile, playback and connection.
struct SettingsView: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var profiles: [Profile] = []
    @State private var locked: Profile?
    @State private var pin = ""
    @State private var failure: String?
    @State private var confirmsLogout = false

    var body: some View {
        @Bindable var player = player
        NavigationStack {
            Form {
                Section("Profile") {
                    ForEach(profiles) { profile in
                        Button { select(profile) } label: {
                            HStack {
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
                    Toggle("Autoplay next video", isOn: $player.autoplay)
                    LabeledContent("SponsorBlock", value: session.skipCategories.isEmpty ? String(localized: "Off") : String(localized: "On"))
                } header: { Text("Playback") } footer: { Text("SponsorBlock follows the setting of your profile on the server.") }
                Section("Server") {
                    LabeledContent("Address", value: session.api?.base.absoluteString ?? "")
                    Button("Disconnect", role: .destructive) { confirmsLogout = true }
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { profiles = (try? await session.api?.profiles()) ?? [] }
            .confirmationDialog("Disconnect from this server?", isPresented: $confirmsLogout, titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) {
                    player.close()
                    session.disconnect()
                }
            }
            .alert("Enter PIN", isPresented: Binding(get: { locked != nil }, set: { if !$0 { locked = nil } })) {
                SecureField("PIN", text: $pin).keyboardType(.numberPad)
                Button("Cancel", role: .cancel) { pin = "" }
                Button("Switch") { if let locked { change(to: locked, pin: pin) }; pin = "" }
            }
        }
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
