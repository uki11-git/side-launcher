import SwiftUI

extension Notification.Name {
    static let duoCalendarOpenURL = Notification.Name("duoCalendarOpenURL")
}

@main
struct DuoCalendarApp: App {
    var body: some Scene {
        WindowGroup {
            CalendarScreen()
                .ignoresSafeArea()
                .onOpenURL { url in
                    NotificationCenter.default.post(name: .duoCalendarOpenURL, object: url)
                }
        }
    }
}

struct CalendarScreen: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> CalendarViewController {
        CalendarViewController()
    }

    func updateUIViewController(_ controller: CalendarViewController, context: Context) {}
}
