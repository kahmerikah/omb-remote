import SwiftUI

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Notifier.registerBackgroundTask()     // must happen before launch finishes
        return true
    }
}

@main
struct OMBRemoteApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.lock)
                .environmentObject(model.tailnet)
                .preferredColorScheme(.dark)
                .toggleStyle(SquashToggleStyle())
                .onOpenURL { model.open($0) }
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active: model.resume()
            case .background: model.pause()
            default: break
            }
        }
    }
}
