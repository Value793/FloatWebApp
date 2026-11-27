import SwiftUI
import UIKit

@main
struct FloatWebAppApp: App {
    @UIApplicationDelegateAdaptor(FWAppDelegate.self) private var appDelegate
    @StateObject private var settings = SettingsStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
        }
    }
}
