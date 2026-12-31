import SwiftUI

/// Chooses what happens when leaving the app. Used in the settings and in the player.
struct LeavingPicker: View {
    @State private var action = LeavingAction.current()

    var body: some View {
        Picker("When leaving the app", selection: $action) { ForEach(LeavingAction.allCases, id: \.self) { Text($0.title).tag($0) } }
            .onAppear { action = .current() }
            .onChange(of: action) { _, new in UserDefaults.standard.set(new.rawValue, forKey: LeavingAction.key) }
    }
}
