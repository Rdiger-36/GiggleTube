import SafariServices
import SwiftUI

/// One page of settings. What only concerns this phone comes first and is never locked,
/// the settings of the profile follow and are locked when the profile may not change the area.
struct SettingsPage<Device: View, Content: View>: View {
    @Environment(Session.self) private var session
    let title: LocalizedStringKey
    let area: String
    @ViewBuilder var device: Device
    @ViewBuilder var content: Content

    var body: some View {
        Form {
            device
            if !session.allows(area) {
                Label("An administrator has locked these settings for this profile.", systemImage: "lock.fill").font(.footnote).foregroundStyle(.secondary)
            }
            Group { content }.disabled(!session.allows(area))
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

extension SettingsPage where Device == EmptyView {
    /// A page that only holds settings of the profile.
    init(title: LocalizedStringKey, area: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, area: area, device: { EmptyView() }, content: content)
    }
}

/// The heading of settings that only concern this phone.
struct DeviceHeader: View {
    let title: LocalizedStringKey

    var body: some View { Label(title, systemImage: "iphone").accessibilityHint("Only on this device") }
}

/// A switch for a setting stored as 0 or 1.
struct SettingToggle: View {
    @Environment(Session.self) private var session
    let title: LocalizedStringKey
    let key: String
    var fallback = false

    var body: some View {
        Toggle(title, isOn: Binding(get: { session.preferences.isOn(key, default: fallback) }, set: { session.set([key: $0 ? "1" : "0"]) }))
    }
}

/// A choice for a setting stored as one of several words.
struct SettingPicker: View {
    @Environment(Session.self) private var session
    let title: LocalizedStringKey
    let key: String
    let fallback: String
    let options: [(String, Text)]

    var body: some View {
        let value = session.settings[key] ?? fallback
        Picker(title, selection: Binding(get: { value }, set: { session.set([key: $0]) })) {
            ForEach(options, id: \.0) { $0.1.tag($0.0) }
            // Another client may have stored a value this app does not know.
            if !options.contains(where: { $0.0 == value }) { Text(value).tag(value) }
        }
        .modifier(AccentRefresh())
    }
}

/// The languages the server knows.
nonisolated enum ServerLanguage {
    static let codes = ["en", "de", "fr", "es", "pt-BR", "pl", "ru", "ja", "hu"]

    /// Lists the languages with their own names, led by the language of the profile.
    static var options: [(String, Text)] {
        [("profile", Text("Language of the profile"))] + codes.map { ($0, Text(Locale(identifier: $0).localizedString(forIdentifier: $0) ?? $0)) }
    }
}

struct AppearanceSettings: View {
    @Environment(Session.self) private var session

    var body: some View {
        SettingsPage(title: "Appearance", area: "appearance") {
            AccentPicker()
            AppIconPicker()
        } content: {
            Section("Titles") {
                SettingPicker(title: "Video titles", key: "video_title", fallback: "translated", options: [("translated", Text("Translated")), ("original", Text("Original"))])
                SettingPicker(title: "Title language", key: "youtube_title_language", fallback: "profile", options: ServerLanguage.options)
                SettingPicker(title: "Language of the profile", key: "language", fallback: "en", options: Array(ServerLanguage.options.dropFirst()))
            }
            Section {
                SettingPicker(title: "Watched videos", key: "watched_style", fallback: "dimmed", options: [
                    ("progress", Text("Progress only")), ("dimmed", Text("Dimmed")), ("grayscale", Text("Black and white")), ("badge_dimmed", Text("Check mark")),
                ])
            }
            Section {
                SettingToggle(title: "Titles without clickbait", key: "dearrow_titles_enabled")
                SettingToggle(title: "Pictures without clickbait", key: "dearrow_thumbnails_enabled")
            } header: { Text("DeArrow") } footer: { Text("Your server asks DeArrow for titles and pictures chosen by its community.") }
            .disabled(!session.allows("playback"))
        }
    }
}

/// What the start page shows and in which order.
struct HomeSettings: View {
    @Environment(Session.self) private var session
    @StoredArrangement(.feed) private var feed
    @AppStorage(DeviceSetting.showsStarted) private var showsStarted = true
    @AppStorage(DeviceSetting.showsPlanned) private var showsPlanned = true

    var body: some View {
        SettingsPage(title: "Home", area: "feed") {
            Section {
                Toggle("Continue watching", isOn: $showsStarted)
                Toggle("Planned for now", isOn: $showsPlanned)
            } header: { DeviceHeader(title: "Rows above the feed") } footer: {
                Text("Hidden videos stay in the library. Both can also be a page in the tab bar.")
            }
            Section { ArrangementPickers(scope: .feed, arrangement: $feed) } header: { DeviceHeader(title: "Order and period") } footer: {
                Text("The limit for the oldest videos below still applies to the feed.")
            }
        } content: {
            Section("Feed") {
                SettingPicker(title: "Date that counts", key: "feed_sort", fallback: "published", options: [("published", Text("By publication")), ("arrival", Text("By arrival"))])
                SettingToggle(title: "Divide by days", key: "feed_day_dividers")
                SettingToggle(title: "Keep watched videos", key: "keep_watched_in_feed")
            }
            Section("Oldest videos") {
                SettingPicker(title: "Unit", key: "feed_max_age_unit", fallback: "months", options: [
                    ("off", Text("No limit")), ("days", Text("Days")), ("weeks", Text("Weeks")), ("months", Text("Months")), ("years", Text("Years")),
                ])
                if session.settings["feed_max_age_unit"] != "off" {
                    SettingPicker(title: "Number", key: "feed_max_age_value", fallback: "6", options: (1...30).map { (String($0), Text(verbatim: String($0))) })
                }
            }
            Section("Hide") {
                SettingToggle(title: "Hide live streams", key: "hide_live_from_feed")
                Picker("Videos for members only", selection: membersOnly) {
                    Text("Show everywhere").tag("00")
                    Text("Only on the channel page").tag("10")
                    Text("Hide everywhere").tag("11")
                }
            }
        }
    }

    /// Joins the two switches of the server: hidden in the feed, hidden on the channel page.
    private var membersOnly: Binding<String> {
        Binding {
            guard session.preferences.isOn("hide_members_only_from_feed") else { return "00" }
            return session.preferences.isOn("hide_members_only_on_channel") ? "11" : "10"
        } set: { session.set(["hide_members_only_from_feed": String($0.prefix(1)), "hide_members_only_on_channel": String($0.suffix(1))]) }
    }
}

struct ShortsSettings: View {
    @StoredArrangement(.shorts) private var shorts
    @AppStorage(DeviceSetting.fillsShorts) private var fillsShorts = false
    @AppStorage(DeviceSetting.dropsSeenShorts) private var dropsSeen = true

    var body: some View {
        SettingsPage(title: "Shorts", area: "feed") {
            Section { ArrangementPickers(scope: .shorts, arrangement: $shorts) } header: { DeviceHeader(title: "Order and period") }
            Section { Toggle("Take seen Shorts out of the feed", isOn: $dropsSeen) } header: { DeviceHeader(title: "Seen Shorts") } footer: {
                Text("A Short counts as seen once you scroll on. Your profile keeps it in the archive, where the web interface can bring it back.")
            }
            Section { Toggle("Shorts fill the screen", isOn: $fillsShorts) } header: { DeviceHeader(title: "Display") } footer: {
                Text("Filling the screen cuts off the sides of Shorts and puts the lower part behind the tab bar.")
            }
        } content: {
            Section {
                SettingPicker(title: "Shorts", key: "show_shorts", fallback: "0", options: [
                    ("1", Text("Show all")), ("selected", Text("Selected channels")), ("0", Text("Not in the feed")), ("disabled", Text("Switch off entirely")),
                ])
            } header: { Text("In the feed") } footer: { Text("Switching Shorts off entirely also removes their tab. To hide only the tab, customize the tab bar.") }
        }
    }
}

/// The resolution videos start with.
struct QualitySettings: View {
    @AppStorage(QualityPreference.wifi) private var wifi = "profile"
    @AppStorage(QualityPreference.mobile) private var mobile = "profile"

    var body: some View {
        SettingsPage(title: "Quality", area: "playback") {
            Section {
                quality("On Wi-Fi", $wifi)
                quality("On mobile data", $mobile)
            } header: { DeviceHeader(title: "Quality") } footer: { Text("Automatic takes what the server picks, up to 1080p. More than 1080p needs a device that decodes AV1: iPhone 15 Pro, iPad Pro with M4, iPad Air with M3, iPad mini with A17 Pro, or newer.") }
        } content: {
            Section("Profile") {
                SettingPicker(title: "Preferred quality", key: "player_quality", fallback: "auto", options: [
                    ("auto", Text("Automatic")), ("hd2160", Text(verbatim: "2160p (4K)")), ("hd1440", Text(verbatim: "1440p")), ("hd1080", Text(verbatim: "1080p")),
                    ("hd720", Text(verbatim: "720p")), ("large", Text(verbatim: "480p")), ("medium", Text(verbatim: "360p")),
                ])
            }
        }
    }

    /// One choice of the quality to start with.
    private func quality(_ title: LocalizedStringKey, _ value: Binding<String>) -> some View {
        Picker(title, selection: value) {
            Text("As in the profile").tag("profile")
            Text("Automatic").tag("auto")
            ForEach(QualityPreference.resolutions, id: \.self) { Text(verbatim: "\($0)p").tag(String($0)) }
        }
    }
}

/// How the search treats channels the profile does not follow.
struct SearchSettings: View {
    @AppStorage(DeviceSetting.findsForeignChannels) private var finds = true
    @AppStorage(DeviceSetting.readsForeignChannels) private var reads = true

    var body: some View {
        Form {
            Section {
                Toggle("Show in search results", isOn: $finds)
            } header: { DeviceHeader(title: "Channels you do not follow") } footer: { Text("When off, the search only lists channels you follow. Videos of other channels still appear.") }
            Section {
                Toggle("Load videos when opened", isOn: $reads)
            } footer: { Text("Your server knows no videos of such a channel at first and has to ask YouTube once.") }
        }
        .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
    }
}

/// What stands below a video.
struct VideoPageSettings: View {
    @AppStorage(DeviceSetting.showsEndCards) private var showsEndCards = true
    @AppStorage(DeviceSetting.asksWithQueue) private var asksWithQueue = true

    var body: some View {
        SettingsPage(title: "Video page and comments", area: "playback") {
            Section { UpNextPickers() } header: { DeviceHeader(title: "Up next") } footer: {
                Text("Also decides what autoplay goes on with. Automatic takes videos with the same tags first, then the channel, then your other subscriptions. Changes count from the next video on. Discover joins the sources once it is switched on.")
            }
            Section { Toggle("Ask while the queue is filled", isOn: $asksWithQueue) } footer: {
                Text("A tap on a video then lets you choose: play it now, play it next or add it to the end. With an empty queue it starts at once.")
            }
            Section { Toggle("Show end cards", isOn: $showsEndCards) } footer: {
                Text("The next two videos appear over the last ten seconds of a video. Your queue comes first.")
            }
        } content: {
            Section { SettingToggle(title: "Suggested videos", key: "watch_show_related", fallback: true) }
            Section {
                SettingPicker(title: "Comments", key: "watch_show_comments", fallback: "disabled", options: [
                    ("disabled", Text("Load when opened")), ("scroll", Text("Show the first one")), ("auto", Text("Load with the video")),
                ])
                SettingPicker(title: "Comments to load", key: "watch_comments_limit", fallback: "100", options: [50, 100, 200, 500, 1000].map { (String($0), Text(verbatim: String($0))) })
            } footer: { Text("Your server needs a few seconds to fetch comments. Loading them with the video hides that wait.") }
            Section("Pictures from videos") {
                SettingPicker(title: "Format", key: "player_screenshot_format", fallback: "jpeg", options: [("jpeg", Text(verbatim: "JPEG")), ("png", Text(verbatim: "PNG"))])
                SettingPicker(title: "Frames per second when stepping", key: "enhance_frame_fps", fallback: "30", options: ["24", "25", "30", "50", "60"].map { ($0, Text(verbatim: $0)) })
            }
        }
    }
}

struct PlaybackPage: View {
    @Environment(Session.self) private var session
    @Environment(PlayerModel.self) private var player
    @AppStorage(DeviceSetting.jumpSeconds) private var jumpSeconds = 10
    @State private var newSpeed = ""

    var body: some View {
        @Bindable var player = player
        SettingsPage(title: "Playback", area: "playback") {
            Section { LeavingPicker() } header: { DeviceHeader(title: "Background") } footer: { Text("Sound only keeps playing on the locked phone and in other apps.") }
            Section {
                Toggle("Autoplay next video", isOn: $player.autoplay)
                Picker("Double tap jumps", selection: $jumpSeconds) { ForEach([5, 10, 15, 20, 30], id: \.self) { Text("\($0) seconds").tag($0) } }
            } header: { DeviceHeader(title: "Controls") }
        } content: {
            Section("When opening") {
                SettingToggle(title: "Start when opened", key: "watch_autoplay_on_load", fallback: true)
                SettingPicker(title: "Audio track", key: "audio_track", fallback: "dubbed", options: [("dubbed", Text("Dubbed in my language")), ("original", Text("Original sound"))])
            }
            Section("Speed") {
                SettingPicker(title: "Standard speed", key: "player_speed", fallback: "1",
                              options: session.preferences.speeds.map { (Self.text($0), Text(verbatim: "\($0.formatted())×")) })
                ForEach(session.preferences.list("player_speed_options"), id: \.self) { Text(verbatim: "\($0)×") }
                    .onDelete { offsets in
                        var list = session.preferences.list("player_speed_options")
                        list.remove(atOffsets: offsets)
                        store(list)
                    }
                HStack {
                    TextField("Own speed, 0.1 to 4", text: $newSpeed).keyboardType(.decimalPad)
                    Button("Add") { add() }.disabled(parsed == nil)
                }
            }
        }
    }

    /// The typed speed, when the server would take it.
    private var parsed: String? {
        guard let value = Double(newSpeed.replacingOccurrences(of: ",", with: ".")), (0.1...4).contains(value) else { return nil }
        return Self.text(Float((value * 100).rounded() / 100))
    }

    /// Writes a speed the way the server does, without a trailing zero.
    private static func text(_ speed: Float) -> String { speed.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).precision(.fractionLength(0...2))) }

    /// Adds the typed speed to the list.
    private func add() {
        guard let parsed else { return }
        let list = session.preferences.list("player_speed_options")
        if !list.contains(parsed) { store(list + [parsed]) }
        newSpeed = ""
    }

    /// Stores the own speeds.
    private func store(_ list: [String]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        session.set(["player_speed_options": String(decoding: data, as: UTF8.self)])
    }
}

struct CaptionSettings: View {
    @Environment(Session.self) private var session

    var body: some View {
        SettingsPage(title: "Captions", area: "playback") {
            Section {
                SettingToggle(title: "Always show captions", key: "player_cc")
                SettingPicker(title: "Language", key: "player_cc_lang", fallback: "profile", options: ServerLanguage.options)
            }
            Section("Style") {
                CaptionText(text: String(localized: "This is how captions look"), preferences: session.preferences, isFullscreen: true)
                    .frame(maxWidth: .infinity).padding(.vertical, 14).listRowBackground(Color.gray)
                CaptionSizeStepper()
                SettingPicker(title: "Color", key: "player_sub_color", fallback: "#ffffff", options: [
                    ("#ffffff", Text("White")), ("#ffff00", Text("Yellow")), ("#00ffff", Text("Cyan")), ("#00ff00", Text("Green")),
                ])
                SettingPicker(title: "Background", key: "player_sub_bg", fallback: "75", options: ["0", "25", "50", "75", "100"].map { ($0, Text(verbatim: "\($0) %")) })
            }
        }
    }
}

struct SponsorBlockSettings: View {
    @Environment(Session.self) private var session

    var body: some View {
        SettingsPage(title: "SponsorBlock", area: "playback") {
            Section {
                SettingToggle(title: "Skip segments", key: "sponsorblock_enabled")
            } footer: { Text("The app asks SponsorBlock with a shortened hash, so the service does not learn which video you watch.") }
            Section("Skip these parts") {
                ForEach(SkipSegment.categories, id: \.self) { category in
                    Toggle(isOn: binding(category)) {
                        HStack {
                            Circle().fill(SkipSegment.color(category)).frame(width: 10, height: 10)
                            Text(SkipSegment.name(category))
                        }
                    }
                }
            }
            .disabled(!session.preferences.isOn("sponsorblock_enabled"))
        }
    }

    /// Adds or removes one category.
    private func binding(_ category: String) -> Binding<Bool> {
        Binding { session.preferences.list("sponsorblock_categories").contains(category) } set: { active in
            let list = session.preferences.list("sponsorblock_categories").filter { $0 != category } + (active ? [category] : [])
            guard let data = try? JSONEncoder().encode(list) else { return }
            session.set(["sponsorblock_categories": String(decoding: data, as: UTF8.self)])
        }
    }
}

/// Reminders of videos that were put off.
struct ReminderSettings: View {
    @Environment(Session.self) private var session
    @Environment(Later.self) private var later
    @AppStorage(Later.remindsKey) private var reminds = false
    @State private var isRefused = false

    var body: some View {
        Form {
            Section {
                Toggle("Remind me of planned videos", isOn: $reminds)
            } header: { DeviceHeader(title: "Reminders") } footer: {
                Text(isRefused ? "Notifications are switched off for this app in the settings of the phone." : "A notification arrives when the time of a planned video has come.")
            }
        }
        .onChange(of: reminds) { _, active in
            Task {
                if active {
                    isRefused = !(await later.enableReminders(session.api))
                    if isRefused { reminds = false }
                } else if let api = session.api { await later.refreshReminders(api) }
            }
        }
        .navigationTitle("Reminders").navigationBarTitleDisplayMode(.inline)
    }
}

/// How links to YouTube find their way into the app.
struct LinkSettings: View {
    @AppStorage(DeviceSetting.offersCopiedLinks) private var offersCopied = true

    var body: some View {
        Form {
            Section {
                Text("Hold a link or open the share menu on the page of the video, then choose GiggleTube. In the row of apps, More and Edit move GiggleTube to the front.")
            } header: { DeviceHeader(title: "From Brave, Chrome and other apps") }
            Section {
                Toggle("Offer copied links", isOn: $offersCopied)
            } footer: {
                Text("After you copy a link elsewhere, the app offers to open it. The app reads the link only when you tap Paste.")
            }
            Section {
                Button("Open Safari extension settings") { Task { await openSafariSettings() } }
            } header: { DeviceHeader(title: "From Safari") } footer: {
                Text("Switch the extension on and allow it for youtube.com, then Safari offers to open videos here. Other browsers do not support it.")
            }
        }
        .navigationTitle("YouTube links").navigationBarTitleDisplayMode(.inline)
    }

    /// Opens the switch of the Safari extension, or the settings of the app on systems that cannot jump there.
    private func openSafariSettings() async {
        if #available(iOS 26.2, *), let app = Bundle.main.bundleIdentifier,
           (try? await SFSafariSettings.openExtensionsSettings(forIdentifiers: [app + ".safari"])) != nil { return }
        if let url = URL(string: UIApplication.openSettingsURLString) { await UIApplication.shared.open(url) }
    }
}

/// Lists, adds and deletes filter rules.
struct FilterSettings: View {
    @Environment(Session.self) private var session
    @State private var rules: [FilterRule] = []
    @State private var pattern = ""
    @State private var field = "title"
    @State private var matchType = "contains"
    @State private var action = "reject"
    @State private var isSaving = false

    var body: some View {
        SettingsPage(title: "Filters", area: "filters") {
            Section {
                TextField("Word or expression", text: $pattern).textInputAutocapitalization(.never).autocorrectionDisabled()
                Picker("Action", selection: $action) { Text("Hide matches").tag("reject"); Text("Show only matches").tag("whitelist") }
                Picker("Search in", selection: $field) { Text("Title").tag("title"); Text("Description").tag("description"); Text("Title and description").tag("both") }
                Picker("Match", selection: $matchType) { Text("Contains").tag("contains"); Text("Regular expression").tag("regex") }
                Button("Add filter") { add() }.disabled(isSaving || pattern.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: { Text("New filter") } footer: { Text("A new filter also takes matching videos out of the current feed. Deleting it does not bring them back.") }
            if !rules.isEmpty {
                Section("Active filters") {
                    ForEach(rules) { rule in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.pattern)
                            HStack(spacing: 4) {
                                Text(rule.action == "reject" ? "Hide matches" : "Show only matches")
                                if let channel = rule.channelTitle { Text(verbatim: "· \(channel)") }
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { offsets in delete(offsets.map { rules[$0].id }) }
                }
            }
        }
        .task { await load() }
    }

    /// Reads the rules again.
    private func load() async { if let list = try? await session.api?.filterRules() { rules = list } }

    /// Stores the typed rule.
    private func add() {
        isSaving = true
        Task {
            do {
                try await session.api?.addFilterRule(pattern: pattern, matchType: matchType, field: field, action: action)
                pattern = ""
                session.listsChanged()
            } catch { session.settingsFailure = error.localizedDescription }
            await load()
            isSaving = false
        }
    }

    /// Deletes rules on the server.
    private func delete(_ ids: [Int]) {
        rules.removeAll { ids.contains($0.id) }
        Task {
            do { for id in ids { try await session.api?.deleteFilterRule(id) } } catch { session.settingsFailure = error.localizedDescription }
            await load()
        }
    }
}

/// Lists the plugins of the server.
struct PluginList: View {
    @Environment(Session.self) private var session
    @State private var plugins: [Plugin] = []
    /// These need secrets or addresses that belong into the web interface.
    private static let webOnly: Set<String> = ["notifications", "tubearchivist"]

    var body: some View {
        SettingsPage(title: "Plugins", area: "plugins") {
            ForEach(plugins) { plugin in
                Section {
                    Toggle(plugin.name, isOn: Binding(get: { plugin.enabled }, set: { change(plugin, $0) })).disabled(!session.isAdmin)
                    if plugin.enabled, !Self.webOnly.contains(plugin.id) { NavigationLink("Settings") { PluginPage(plugin: plugin) } }
                } footer: { Text(plugin.description) }
            }
            if !session.isAdmin { Text("Only an administrator can switch plugins.").font(.footnote).foregroundStyle(.secondary) }
        }
        .task { if let list = try? await session.api?.plugins() { plugins = list } }
    }

    /// Switches a plugin and takes over the answer.
    private func change(_ plugin: Plugin, _ enabled: Bool) {
        if let index = plugins.firstIndex(where: { $0.id == plugin.id }) { plugins[index].enabled = enabled }
        Task {
            do { if let list = try await session.api?.setPlugin(plugin.id, enabled: enabled) { plugins = list } } catch {
                session.settingsFailure = error.localizedDescription
                if let list = try? await session.api?.plugins() { plugins = list }
            }
        }
    }
}

/// Shows the settings a plugin describes itself.
struct PluginPage: View {
    @Environment(Session.self) private var session
    let plugin: Plugin
    @State private var settings: PluginSettings?

    var body: some View {
        Form {
            if let settings {
                if settings.definitions.isEmpty { Text("This plugin has no settings.").foregroundStyle(.secondary) }
                ForEach(settings.definitions) { definition in
                    Section { row(definition).disabled(definition.adminOnly == true && !session.isAdmin) } footer: { Text(definition.description ?? "") }
                }
            } else { ProgressView().frame(maxWidth: .infinity) }
        }
        .navigationTitle(plugin.name).navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    /// Builds the control that fits the type.
    @ViewBuilder private func row(_ definition: PluginSettings.Definition) -> some View {
        let value = settings?.settings[definition.key] ?? .number(0)
        switch definition.type ?? "slider" {
        case "toggle":
            Toggle(definition.label, isOn: Binding(get: { value.number == 1 }, set: { change(definition.key, .number($0 ? 1 : 0)) }))
        case "select":
            Picker(definition.label, selection: Binding(get: { value.text }, set: { change(definition.key, .text($0)) })) {
                ForEach(definition.options ?? [], id: \.value) { Text($0.label).tag($0.value) }
            }
        case "slider":
            Stepper(value: Binding(get: { value.number }, set: { change(definition.key, .number($0)) }),
                    in: (definition.min ?? 0)...max(definition.min ?? 0, definition.max ?? 100), step: definition.step ?? 1) {
                LabeledContent(definition.label, value: value.number.formatted())
            }
        default:
            LabeledContent(definition.label) { Text("In the browser").foregroundStyle(.secondary) }
        }
    }

    /// Reads the settings.
    private func load() async {
        do { settings = try await session.api?.pluginSettings(plugin.id) } catch { session.settingsFailure = error.localizedDescription }
    }

    /// Shows the new value at once and stores it.
    private func change(_ key: String, _ value: PluginValue) {
        settings?.settings[key] = value
        Task { do { try await session.api?.updatePlugin(plugin.id, key: key, value: value) } catch { session.settingsFailure = error.localizedDescription; await load() } }
    }
}
