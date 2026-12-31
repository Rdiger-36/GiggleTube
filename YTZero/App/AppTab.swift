import SwiftUI

/// A place the tab bar can lead to.
nonisolated enum AppTab: String, Hashable, CaseIterable, Sendable {
    case home, shorts, subscriptions, continueWatching, planned, history, liked, downloads, library, search

    /// Start and search always stay, the first because it leads to the settings.
    static let choices = allCases.filter { $0 != .home && $0 != .search }
    /// The bar of an iPhone holds five entries, two of them are fixed.
    static let limit = 3
    static let storageKey = "tabBar"
    static let standard = "shorts,subscriptions,library"

    /// Reads the stored choice and drops everything that does not fit.
    static func decode(_ text: String) -> [AppTab] {
        var result: [AppTab] = []
        for tab in text.split(separator: ",").compactMap({ AppTab(rawValue: String($0)) }) where choices.contains(tab) && !result.contains(tab) { result.append(tab) }
        return Array(result.prefix(limit))
    }

    /// Writes a choice in the stored form.
    static func encode(_ tabs: [AppTab]) -> String { tabs.map(\.rawValue).joined(separator: ",") }

    /// The complete bar. Shorts leave it when the profile switched them off.
    static func bar(_ text: String, showsShorts: Bool) -> [AppTab] {
        [.home] + decode(text).filter { showsShorts || $0 != .shorts } + [.search]
    }

    /// The entry next to a tab, or nil at either end.
    static func neighbour(in bar: [AppTab], of tab: AppTab, _ step: Int) -> AppTab? {
        guard let index = bar.firstIndex(of: tab), bar.indices.contains(index + step) else { return nil }
        return bar[index + step]
    }

    var title: LocalizedStringResource {
        switch self {
        case .home: "Home"
        case .shorts: "Shorts"
        case .subscriptions: "Subscriptions"
        case .continueWatching: "Continue watching"
        case .planned: "Planned"
        case .history: "History"
        case .liked: "Liked videos"
        case .downloads: "Downloads"
        case .library: "Library"
        case .search: "Search"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .shorts: "bolt.fill"
        case .subscriptions: "rectangle.stack.fill"
        case .continueWatching: "play.circle.fill"
        case .planned: "clock.fill"
        case .history: "clock.arrow.circlepath"
        case .liked: "hand.thumbsup.fill"
        case .downloads: "arrow.down.circle.fill"
        case .library: "books.vertical.fill"
        case .search: "magnifyingglass"
        }
    }
}

/// Lets the user choose and order the entries of the tab bar.
struct TabBarSettings: View {
    @AppStorage(AppTab.storageKey) private var stored = AppTab.standard
    @AppStorage(DeviceSetting.swipesTabs) private var swipesTabs = true

    var body: some View {
        let chosen = AppTab.decode(stored)
        List {
            Section {
                ForEach(chosen, id: \.self) { label($0) }
                    .onMove { source, target in change { $0.move(fromOffsets: source, toOffset: target) } }
                    .onDelete { offsets in change { $0.remove(atOffsets: offsets) } }
            } header: { DeviceHeader(title: "In the bar") } footer: {
                Text("Home and Search always stay. Three more entries fit between them.")
            }
            Section("Available") {
                // Another kind of id than above, otherwise a row that changes the section keeps its look without handles.
                ForEach(AppTab.choices.filter { !chosen.contains($0) }, id: \.rawValue) { tab in
                    Button { withAnimation { change { $0.append(tab) } } } label: {
                        HStack {
                            label(tab)
                            Spacer()
                            Image(systemName: "plus.circle.fill").foregroundStyle(.green)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).disabled(chosen.count >= AppTab.limit)
                }
            }
            Section { Toggle("Swipe between tabs", isOn: $swipesTabs) }
            if stored != AppTab.standard { Button("Restore the standard") { withAnimation { stored = AppTab.standard } } }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Tab bar").navigationBarTitleDisplayMode(.inline)
    }

    /// Name and symbol of one entry.
    private func label(_ tab: AppTab) -> some View { Label { Text(tab.title) } icon: { Image(systemName: tab.symbol) } }

    /// Stores a changed choice.
    private func change(_ edit: (inout [AppTab]) -> Void) {
        var tabs = AppTab.decode(stored)
        edit(&tabs)
        stored = AppTab.encode(tabs)
    }
}
