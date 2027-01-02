import SwiftUI

/// Videos of channels the profile does not follow yet.
struct DiscoverView: View {
    @Environment(Session.self) private var session
    @Environment(Discover.self) private var discover
    @AppStorage(DeviceSetting.discovers) private var discovers = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 20) {
                if !discovers { offer } else {
                    CardGrid { ForEach(discover.videos) { VideoCard(video: $0) } }
                    status
                }
            }
            .padding(.vertical, 8)
        }
        .refreshable { await discover.load(session.api, again: true) }
        .navigationTitle("Discover").navigationBarTitleDisplayMode(.inline)
        .task(id: discovers) {
            discover.use(session)
            await discover.load(session.api)
        }
    }

    /// Explains what the page does before anything is sent.
    private var offer: some View {
        ContentUnavailableView {
            Label("Find new channels", systemImage: "sparkles")
        } description: {
            Text("The app picks words from the titles you watched and liked, from your tags and subscriptions. Your server searches YouTube for them, so YouTube sees these words.")
        } actions: { Button("Switch on") { withAnimation { discovers = true } }.buttonStyle(.glassProminent) }
            .padding(.top, 60)
    }

    /// What stands below the videos or in place of them.
    @ViewBuilder private var status: some View {
        if let failure = discover.failure {
            ContentUnavailableView {
                Label("Could not load", systemImage: "wifi.exclamationmark")
            } description: { Text(failure) } actions: { Button("Try again") { reload() }.buttonStyle(.glass) }
        } else if discover.videos.isEmpty {
            if discover.isLoading || !discover.hasAsked { ProgressView().controlSize(.large).padding(40) } else {
                ContentUnavailableView("Nothing found", systemImage: "sparkles", description: Text("Watch or like a few videos first, or pull down to look for something else.")).padding(.top, 60)
            }
        } else {
            Button { reload() } label: {
                if discover.isLoading { ProgressView() } else { Label("Show others", systemImage: "arrow.clockwise") }
            }
            .buttonStyle(.glass).disabled(discover.isLoading).padding(.vertical, 12)
        }
    }

    /// Looks for other videos.
    private func reload() { Task { await discover.load(session.api, again: true) } }
}

/// The switch for the page and what was hidden on it.
struct DiscoverSettings: View {
    @Environment(Session.self) private var session
    @Environment(Discover.self) private var discover
    @AppStorage(DeviceSetting.discovers) private var discovers = false

    var body: some View {
        Form {
            Section { Toggle("Suggest videos of other channels", isOn: $discovers) } header: { DeviceHeader(title: "Discover") } footer: {
                Text("The app picks words from the titles you watched and liked, from your tags and subscriptions. Your server searches YouTube for them, so YouTube sees these words.")
            }
            Section { Button("Show hidden suggestions again") { discover.forgetHidden() }.disabled(!discover.hidesAnything) } footer: {
                Text("New suggestions come once a day, or when you pull the page down. You find it in the library and can add it to the tab bar.")
            }
            if !discover.hiddenChannels.isEmpty {
                Section {
                    ForEach(discover.hiddenChannels, id: \.id) { channel in
                        HStack {
                            Text(channel.title).lineLimit(1)
                            Spacer()
                            Button("Suggest again") { withAnimation { discover.showChannel(channel.id) } }.buttonStyle(.borderless)
                        }
                    }
                } header: { Text("Hidden channels") } footer: {
                    Text("These channels appear neither in Discover nor below \"Up next\". Channels you follow stay on the start page.")
                }
            }
        }
        .navigationTitle("Discover").navigationBarTitleDisplayMode(.inline)
        .task {
            discover.use(session)
            await discover.nameHiddenChannels(session.api)
        }
    }
}
