import SwiftUI
import UserNotifications

@main struct MyApp: App {
    /// Lets journey alerts appear as banners even while TrekTrack is open.
    private let notificationPresenter = NotificationPresenter()

    init() {
        UNUserNotificationCenter.current().delegate = notificationPresenter
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
