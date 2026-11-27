import UIKit
import WebKit

/// 真机桌面悬浮管理器：在 SpringBoard（主屏）之上创建一个独立 UIWindow 承载网页悬浮窗。
/// 说明：iOS 只允许把独立 UIWindow 显示在「自己的 WindowScene 层级」最上层；
/// 换到其它第三方 App 后仍会被盖住。想要真正覆盖任意 App，需要越狱（如用 FLEX / SpringBoard tweak）。
final class DesktopFloatManager {
    static let shared = DesktopFloatManager()

    private var floatWindow: UIWindow?
    private var webView: WKWebView?

    func launch(url: URL, size: CGSize) {
        // 复用已有窗口
        if floatWindow == nil {
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first
            else { return }

            let win = UIWindow(windowScene: scene)
            win.windowLevel = .alert + 1
            win.backgroundColor = .clear

            let container = UIView(frame: CGRect(origin: CGPoint(x: 30, y: 120), size: size))
            container.backgroundColor = .white
            container.layer.cornerRadius = 12
            container.layer.shadowRadius = 8
            container.layer.shadowOpacity = 0.3
            container.clipsToBounds = false

            // 顶部拖动条
            let bar = UIView(frame: CGRect(x: 0, y: 0, width: size.width, height: 28))
            bar.backgroundColor = UIColor(white: 0.1, alpha: 0.8)

            let close = UIButton(type: .system)
            close.frame = CGRect(x: size.width - 34, y: 2, width: 28, height: 24)
            close.setTitle("✕", for: .normal)
            close.setTitleColor(.white, for: .normal)
            close.addTarget(self, action: #selector(dismiss), for: .touchUpInside)
            bar.addSubview(close)

            let web = WKWebView(frame: CGRect(x: 0, y: 28,
                                              width: size.width,
                                              height: size.height - 28))
            web.load(URLRequest(url: url))
            self.webView = web

            container.addSubview(bar)
            container.addSubview(web)
            win.rootViewController = UIViewController()
            win.rootViewController?.view.addSubview(container)
            win.makeKeyAndVisible()

            self.floatWindow = win

            // 拖动
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            bar.addGestureRecognizer(pan)
        } else {
            webView?.load(URLRequest(url: url))
        }
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        guard let container = g.view?.superview else { return }
        let t = g.translation(in: container.superview)
        container.center = CGPoint(x: container.center.x + (g.velocity(in: container.superview).x > 0 ? 1 : -1) * abs(t.x) * 0.02,
                                   y: container.center.y + t.y * 0.02)
        g.setTranslation(.zero, in: container.superview)
    }

    @objc private func dismiss() {
        floatWindow?.isHidden = true
        floatWindow = nil
        webView = nil
    }
}
