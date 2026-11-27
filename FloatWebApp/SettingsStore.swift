import SwiftUI
import Foundation

/// 全局设置：网址 + 悬浮窗尺寸，自动持久化到 UserDefaults。
final class SettingsStore: ObservableObject {
    @Published var url: String {
        didSet { UserDefaults.standard.set(url, forKey: "floatUrl") }
    }
    @Published var windowWidth: Double {
        didSet { UserDefaults.standard.set(windowWidth, forKey: "floatWidth") }
    }
    @Published var windowHeight: Double {
        didSet { UserDefaults.standard.set(windowHeight, forKey: "floatHeight") }
    }

    init() {
        self.url = UserDefaults.standard.string(forKey: "floatUrl") ?? ""
        let savedWidth = UserDefaults.standard.double(forKey: "floatWidth")
        let savedHeight = UserDefaults.standard.double(forKey: "floatHeight")

        // Reject corrupt/non-finite persisted values before SwiftUI/Int conversion.
        self.windowWidth = savedWidth.isFinite && savedWidth > 0
            ? min(500, max(150, savedWidth)) : 300
        self.windowHeight = savedHeight.isFinite && savedHeight > 0
            ? min(700, max(200, savedHeight)) : 450
    }

    /// 规范化 URL：无 scheme 时补 https://
    func normalizedURL() -> URL? {
        var s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://" + s
        }
        guard let result = URL(string: s),
              ["http", "https"].contains(result.scheme?.lowercased() ?? ""),
              let host = result.host, !host.isEmpty else { return nil }
        return result
    }
}
