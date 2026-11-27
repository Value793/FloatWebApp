import UIKit

/// Keep the original local browser independent from the optional remote renderer.
final class PiPRootViewController: UITabBarController {
    private let localBrowser = PiPBrowserViewController()
    private let remoteBrowser = ServerBrowserViewController()

    override func viewDidLoad() {
        super.viewDidLoad()
        localBrowser.tabBarItem = UITabBarItem(title: "本地网页", image: UIImage(systemName: "globe"), tag: 0)
        remoteBrowser.tabBarItem = UITabBarItem(title: "服务器", image: UIImage(systemName: "server.rack"), tag: 1)
        viewControllers = [localBrowser, remoteBrowser]
        localBrowser.onWillStartPictureInPicture = { [weak self] in self?.remoteBrowser.shutdown() }
        remoteBrowser.onWillConnect = { [weak self] in self?.localBrowser.stopPictureInPicture() }
    }

    func shutdown() {
        localBrowser.shutdown()
        remoteBrowser.shutdown()
    }
}
