import SwiftUI

/// 模拟器专用的浮窗预览控制器：在当前进程内弹出一个可拖动、可缩放的 SwiftUI 窗口。
enum FloatPreview {
    static func open(url: URL, size: CGSize) {
        let hosting = UIHostingController(
            rootView: FloatWindowView(url: url, initialSize: size))
        hosting.view.backgroundColor = .clear

        // 挂在当前最顶层窗口上，模拟悬浮效果
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first,
              let window = windowScene.windows.first(where: { $0.isKeyWindow })
        else { return }

        hosting.view.frame = CGRect(origin: CGPoint(x: 40, y: 120), size: size)
        window.addSubview(hosting.view)
        window.bringSubviewToFront(hosting.view)
    }
}
