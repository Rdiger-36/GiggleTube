import SwiftUI
import UserNotifications

/// Decides which orientations are allowed. Only an open player may turn to landscape on a phone.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static var allowsLandscape = false

    /// Takes over the reminders, so tapping one opens its video.
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// Opens the video of a tapped reminder. The system demands its answer on the main thread, so both calls stay there.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["video"] as? String, let url = URL(string: "giggletube://watch?v=\(id)") else { return }
        await UIApplication.shared.open(url)
    }

    /// Shows a reminder even while the app is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }

    /// Notes whom to tell when all news about copied files are handled. The session itself starts with the app.
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        TransferSession.completion = completionHandler
    }

    /// Answers the system before every rotation.
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        UIDevice.isPad ? .all : Self.allowsLandscape ? .allButUpsideDown : .portrait
    }

    /// Allows or forbids landscape and turns the interface when asked to.
    static func setLandscape(allowed: Bool, rotateTo mask: UIInterfaceOrientationMask? = nil) {
        allowsLandscape = allowed
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        if let mask { scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) }
    }

    /// Turns the interface without the cross fade of the system, which would show the picture of the player twice.
    /// The rotation itself is drawn by the system outside of the app and cannot be switched off.
    static func turn(to mask: UIInterfaceOrientationMask) {
        UIView.setAnimationsEnabled(false)
        setLandscape(allowed: true, rotateTo: mask)
        Task {
            // The system turns a moment later and asks only then whether to animate. It may also refuse, so this ends in any case.
            for _ in 0..<40 where !isTurned(to: mask) { try? await Task.sleep(for: .milliseconds(16)) }
            try? await Task.sleep(for: .milliseconds(100))
            UIView.setAnimationsEnabled(true)
        }
    }

    /// Tells whether the interface already stands as wanted.
    private static func isTurned(to mask: UIInterfaceOrientationMask) -> Bool {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return true }
        return mask.contains(UIInterfaceOrientationMask(rawValue: 1 << scene.effectiveGeometry.interfaceOrientation.rawValue))
    }
}

@main
struct GiggleTubeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var session = Session()
    @State private var player = PlayerModel()
    @State private var branding = Branding()
    @State private var later = Later()
    @State private var downloads = Downloads()
    @State private var discover = Discover()
    @State private var sync = SettingsSync()
    @AppStorage(DeviceSetting.accent) private var accent = ""

    var body: some Scene {
        let color = Accent.color(accent, server: session.settings["app_icon_color"])
        WindowGroup {
            RootView()
                .environment(session)
                .environment(player)
                .environment(branding)
                .environment(later)
                .environment(downloads)
                .environment(discover)
                .environment(sync)
                .preferredColorScheme(.dark)
                .tint(color)
                // Dialogs and text fields of UIKit do not know the color of SwiftUI.
                .onChange(of: color, initial: true) { Task { Accent.applyToWindows(color) } }
        }
    }
}
