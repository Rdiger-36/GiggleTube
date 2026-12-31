import SwiftUI
import UserNotifications

/// A moment a video can be put off to.
nonisolated struct LaterSlot: Identifiable, Hashable, Sendable {
    enum Kind: String, Sendable { case noon, evening, tomorrow, tomorrowNoon, tomorrowEvening, weekend }
    var kind: Kind
    var date: Date
    /// The word the server knows for this moment, nil when only the app can keep it.
    var bucket: String?
    var id: Kind { kind }

    /// Lists the moments that still lie ahead. The hours are the ones the server uses.
    static func upcoming(now: Date = .now, calendar: Calendar = .current) -> [LaterSlot] {
        let today = calendar.startOfDay(for: now)
        /// Builds a moment some days from today.
        func at(_ days: Int, _ hour: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: days, to: today) ?? today
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        }
        let weekday = calendar.component(.weekday, from: now)
        var slots = [
            LaterSlot(kind: .noon, date: at(0, 12)), LaterSlot(kind: .evening, date: at(0, 19), bucket: "tonight"),
            LaterSlot(kind: .tomorrow, date: at(1, 6), bucket: "tomorrow"), LaterSlot(kind: .tomorrowNoon, date: at(1, 12)),
            LaterSlot(kind: .tomorrowEvening, date: at(1, 19), bucket: "tomorrow_evening"),
        ]
        // On the weekend itself the server would show the video right away.
        if (2...6).contains(weekday) { slots.append(LaterSlot(kind: .weekend, date: at(7 - weekday, 0), bucket: "weekend")) }
        return slots.filter { $0.date > now }
    }

    /// Finds the last moment the server knows before a free time, so the web interface comes as close as it can.
    static func bucket(before date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        upcoming(now: now, calendar: calendar).filter { $0.bucket != nil && $0.date <= date }.max { $0.date < $1.date }?.bucket ?? "today"
    }

    var name: LocalizedStringKey {
        switch kind {
        case .noon: "This noon"
        case .evening: "This evening"
        case .tomorrow: "Tomorrow morning"
        case .tomorrowNoon: "Tomorrow noon"
        case .tomorrowEvening: "Tomorrow evening"
        case .weekend: "On the weekend"
        }
    }

    var symbol: String {
        switch kind {
        case .noon, .tomorrowNoon: "sun.max"
        case .evening, .tomorrowEvening: "moon"
        case .tomorrow: "sunrise"
        case .weekend: "calendar"
        }
    }
}

/// Videos that are put off. The server keeps them, the app adds the free times the server has no word for.
@Observable
final class Later {
    private struct Exact: Codable { var date: Date; var bucket: String }

    /// Changes whenever a video was put off or taken back.
    private(set) var revision = 0
    @ObservationIgnored private var exact: [String: Exact] = [:]
    @ObservationIgnored private var key = ""

    /// Reads the free times of the active profile.
    func use(_ session: Session) {
        key = "later \(session.api?.base.absoluteString ?? "") \(session.profile?.id ?? 0)"
        exact = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Exact].self, from: $0) } ?? [:]
        revision += 1
    }

    /// The moment a video is due. A change made in the web interface wins over a free time from the app.
    func date(_ video: Video) -> Date? {
        if let own = exact[video.id], own.bucket == video.bucket { return own.date }
        return video.showFrom
    }

    /// Puts a video off to a moment, or saves it without one.
    func schedule(_ video: Video, at date: Date?, bucket: String?, api: APIClient) async throws {
        let word = bucket ?? date.map { LaterSlot.bucket(before: $0) } ?? "today"
        try await api.schedule(video.id, bucket: word)
        exact[video.id] = bucket == nil ? date.map { Exact(date: $0, bucket: word) } : nil
        save()
        await refreshReminders(api)
    }

    /// Brings a video back into the feed.
    func remove(_ video: Video, api: APIClient) async throws {
        try await api.watchLater(video.id, false)
        exact[video.id] = nil
        save()
        await refreshReminders(api)
    }

    /// Loads all videos that are put off, the next one first.
    func videos(_ api: APIClient) async throws -> [Video] {
        let list = try await api.videos(.watchLater)
        let known = Set(list.map(\.id))
        // Watched and removed videos no longer need their time.
        if exact.keys.contains(where: { !known.contains($0) }) {
            exact = exact.filter { known.contains($0.key) }
            store()
        }
        return list.sorted { (date($0) ?? .distantPast) < (date($1) ?? .distantPast) }
    }

    /// Stores the free times and tells the views.
    private func save() {
        store()
        revision += 1
    }

    /// Writes the free times.
    private func store() { if let data = try? JSONEncoder().encode(exact) { UserDefaults.standard.set(data, forKey: key) } }

    // MARK: Reminders

    static let remindsKey = "remindsOfLater"

    /// Asks for the permission and plans the reminders. Returns whether they are allowed.
    func enableReminders(_ api: APIClient?) async -> Bool {
        guard (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true else { return false }
        if let api { await refreshReminders(api) }
        return true
    }

    /// Plans one reminder for each video ahead. This also covers what was put off in the web interface.
    func refreshReminders(_ api: APIClient) async {
        let center = UNUserNotificationCenter.current()
        guard UserDefaults.standard.bool(forKey: Self.remindsKey) else { return center.removeAllPendingNotificationRequests() }
        guard let list = try? await videos(api) else { return }
        center.removeAllPendingNotificationRequests()
        // The system keeps at most 64 of them.
        for video in list.filter({ (date($0) ?? .distantPast) > .now }).prefix(60) {
            guard let date = date(video) else { continue }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Time to watch")
            content.body = video.title
            content.sound = .default
            content.userInfo = ["video": video.id]
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            try? await center.add(UNNotificationRequest(identifier: video.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}

/// The entries for putting a video off, to be placed inside a menu.
struct LaterItems: View {
    @Environment(Session.self) private var session
    @Environment(Later.self) private var later
    let video: Video
    /// Opens the calendar for a free time.
    let pick: () -> Void
    /// Tells whether the video is put off now, or why that failed.
    let done: (Result<Bool, any Error>) -> Void

    var body: some View {
        ForEach(LaterSlot.upcoming()) { slot in
            Button { put(at: slot.date, bucket: slot.bucket) } label: {
                // A menu shows the second text as a subtitle only when the parts are not wrapped in a label.
                Text(slot.name)
                Text(slot.date, format: .dateTime.weekday(.abbreviated).hour().minute())
                Image(systemName: slot.symbol)
            }
        }
        Button("Choose a time", systemImage: "calendar.badge.clock", action: pick)
        Button("Without a time", systemImage: "clock") { put(at: nil, bucket: "today") }
        if video.queued {
            Button("Back into the feed", systemImage: "arrow.uturn.backward", role: .destructive) {
                run { try await later.remove(video, api: $0) } result: { false }
            }
        }
    }

    /// Puts the video off.
    private func put(at date: Date?, bucket: String?) {
        run { try await later.schedule(video, at: date, bucket: bucket, api: $0) } result: { true }
    }

    /// Runs one change and reports how it went.
    private func run(_ action: @escaping (APIClient) async throws -> Void, result: @escaping () -> Bool) {
        guard let api = session.api else { return }
        Task { do { try await action(api); done(.success(result())) } catch { done(.failure(error)) } }
    }
}

/// Lets the user choose any moment.
struct LaterPicker: View {
    @Environment(Session.self) private var session
    @Environment(Later.self) private var later
    @Environment(\.dismiss) private var dismiss
    let video: Video
    let done: (Result<Bool, any Error>) -> Void
    @State private var date = Date.now.addingTimeInterval(3600)

    var body: some View {
        NavigationStack {
            Form { DatePicker("Show from", selection: $date, in: Date.now...).datePickerStyle(.graphical) }
                .navigationTitle("Later").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
                }
        }
        .presentationDetents([.large])
    }

    /// Stores the chosen moment.
    private func save() {
        guard let api = session.api else { return }
        dismiss()
        Task { do { try await later.schedule(video, at: date, bucket: nil, api: api); done(.success(true)) } catch { done(.failure(error)) } }
    }
}
