import UIKit

/// Independent entry point for the normally signed iOS 15+ PiP target.
@main
final class FloatWebPiPApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = PiPBrowserViewController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) {
        (window?.rootViewController as? PiPBrowserViewController)?.shutdown()
    }
}
