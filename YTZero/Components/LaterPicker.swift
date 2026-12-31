import SwiftUI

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
