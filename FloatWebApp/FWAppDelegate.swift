import UIKit
import SwiftUI

/// The ObjC main entry selects the normal UI or the independent overlay process.
@objc(FWAppDelegate)
final class FWAppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private let settings = SettingsStore()

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UIHostingController(
            rootView: ContentView().environmentObject(settings)
        )
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}
