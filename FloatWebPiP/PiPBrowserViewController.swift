import UIKit
import WebKit

final class PiPBrowserViewController: UIViewController, UITextFieldDelegate {
    private let urlField = UITextField()
    private let widthField = UITextField()
    private let heightField = UITextField()
    private let browserStatus = UILabel()
    private let pipStatus = UILabel()
    private let captureStatus = UILabel()
    private let startButton = UIButton(type: .system)
    private let stopButton = UIButton(type: .system)
    private let sourcePreview = SampleBufferPreviewView(frame: .zero)
    private let webView: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.isOpaque = false
        view.backgroundColor = .systemBackground
        return view
    }()
    private lazy var viewportView = WebViewportView(webView: webView)
    private lazy var pip = WebPictureInPictureCoordinator(webView: webView, sourceView: sourcePreview)
    private var initiallyLoaded = false
    private var mainFrameHTTPError: Int?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        webView.navigationDelegate = self
        webView.uiDelegate = self
        restoreSettings()
        buildInterface()
        pip.onStateChange = { [weak self] in self?.renderPiPState() }
        pip.onRestoreInterface = { [weak self] completion in
            guard let self = self, let window = self.view.window else {
                completion(false)
                return
            }
            self.tabBarController?.selectedViewController = self
            window.makeKeyAndVisible()
            self.view.endEditing(true)
            self.view.layoutIfNeeded()
            completion(true)
        }
        renderPiPState()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        pip.setForeground(UIApplication.shared.applicationState == .active)
        if !initiallyLoaded {
            initiallyLoaded = true
            openAddress()
        }
    }

    var onWillStartPictureInPicture: (() -> Void)?
    func stopPictureInPicture() { pip.stop() }
    func shutdown() { pip.shutdown() }

    private func restoreSettings() {
        let defaults = UserDefaults.standard
        let savedURL = defaults.string(forKey: "pip.webURL") ?? "https://example.com"
        urlField.text = Self.validatedURL(savedURL) == nil ? "https://example.com" : savedURL
        let width = defaults.integer(forKey: "pip.viewportWidth")
        let height = defaults.integer(forKey: "pip.viewportHeight")
        let validWidth = (240...1920).contains(width) ? width : 390
        let validHeight = (160...1920).contains(height) ? height : 600
        widthField.text = String(validWidth)
        heightField.text = String(validHeight)
        viewportView.viewportSize = CGSize(width: CGFloat(validWidth), height: CGFloat(validHeight))
    }

    private func buildInterface() {
        let byline = label("作者：@ZX404", size: 11)
        byline.textAlignment = .center
        byline.textColor = .secondaryLabel
        let title = label("网页画中画", size: 23, weight: .bold)
        title.accessibilityTraits = .header
        configureField(urlField, placeholder: "http:// 或 https:// 网页地址")
        urlField.keyboardType = .URL
        urlField.autocapitalizationType = .none
        urlField.autocorrectionType = .no
        urlField.spellCheckingType = .no
        urlField.returnKeyType = .go
        urlField.accessibilityLabel = "网页地址"
        let open = button("打开", action: #selector(openAddress))
        open.widthAnchor.constraint(equalToConstant: 56).isActive = true
        let addressRow = row([urlField, open])
        addressRow.heightAnchor.constraint(equalToConstant: 40).isActive = true

        configureField(widthField, placeholder: "宽")
        configureField(heightField, placeholder: "高")
        widthField.keyboardType = .numberPad
        heightField.keyboardType = .numberPad
        widthField.accessibilityLabel = "网页视口宽度，240 至 1920 点"
        heightField.accessibilityLabel = "网页视口高度，160 至 1920 点"
        let sizeLabel = label("视口", size: 13)
        sizeLabel.setContentHuggingPriority(.required, for: .horizontal)
        let apply = button("应用尺寸", action: #selector(applyViewport))
        apply.widthAnchor.constraint(equalToConstant: 78).isActive = true
        let dimensions = row([sizeLabel, widthField, label("×", size: 14), heightField, apply])
        // Both fields must share an ancestor before activating a cross-view constraint.
        widthField.widthAnchor.constraint(equalTo: heightField.widthAnchor).isActive = true
        dimensions.heightAnchor.constraint(equalToConstant: 36).isActive = true
        let hint = label("宽 240–1920、高 160–1920 点；浮窗最终尺寸由系统决定。", size: 11)
        hint.numberOfLines = 2
        hint.textColor = .secondaryLabel

        startButton.setTitle("开始画中画", for: .normal)
        startButton.addTarget(self, action: #selector(startPiP), for: .touchUpInside)
        stopButton.setTitle("停止", for: .normal)
        stopButton.addTarget(self, action: #selector(stopPiP), for: .touchUpInside)
        let actions = row([startButton, stopButton])
        actions.distribution = .fillEqually
        pipStatus.font = .systemFont(ofSize: 11)
        pipStatus.numberOfLines = 3
        pipStatus.accessibilityTraits = .updatesFrequently
        let pipControls = column([actions, pipStatus], spacing: 2)
        let sourceColumn = column([label("浮窗源预览", size: 10), sourcePreview], spacing: 2)
        sourceColumn.widthAnchor.constraint(equalToConstant: 100).isActive = true
        sourcePreview.heightAnchor.constraint(equalToConstant: 72).isActive = true
        let pipRow = row([sourceColumn, pipControls])
        pipRow.alignment = .center
        // Outside a scroll view and always in the visible layout. Never hide or move off screen.

        browserStatus.font = .systemFont(ofSize: 11)
        browserStatus.numberOfLines = 2
        browserStatus.text = "正在准备网页…"
        captureStatus.font = .systemFont(ofSize: 11)
        captureStatus.textColor = .secondaryLabel
        captureStatus.numberOfLines = 3
        let footer = label(
            "浮窗展示网页图像；点按、输入和滚动请返回 App。\n后台网页可能冻结，浮窗可能只保留最后一帧。", size: 11
        )
        footer.numberOfLines = 3
        footer.textColor = .secondaryLabel
        let root = column([
            byline, title, addressRow, dimensions, hint, pipRow, browserStatus, viewportView, captureStatus, footer
        ], spacing: 7)
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            root.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            root.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            root.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])
        viewportView.setContentHuggingPriority(.defaultLow, for: .vertical)
        viewportView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        let minimumPreview = viewportView.heightAnchor.constraint(greaterThanOrEqualToConstant: 100)
        minimumPreview.priority = .defaultLow
        minimumPreview.isActive = true
    }

    private func configureField(_ field: UITextField, placeholder: String) {
        field.borderStyle = .roundedRect
        field.placeholder = placeholder
        field.font = .systemFont(ofSize: 14)
        field.clearButtonMode = .whileEditing
        field.delegate = self
        let toolbar = UIToolbar()
        toolbar.items = [
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(title: "完成", style: .done, target: self, action: #selector(dismissKeyboard))
        ]
        toolbar.sizeToFit()
        field.inputAccessoryView = toolbar
    }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight = .regular) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: size, weight: weight)
        return label
    }

    private func button(_ title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func row(_ views: [UIView]) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .horizontal
        stack.spacing = 6
        return stack
    }

    private func column(_ views: [UIView], spacing: CGFloat) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .vertical
        stack.spacing = spacing
        return stack
    }

    private static func validatedURL(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              let url = components.url else { return nil }
        if let port = components.port, !(1...65535).contains(port) { return nil }
        return url
    }

    @objc private func openAddress() {
        guard let url = Self.validatedURL(urlField.text ?? "") else {
            setBrowserStatus("地址格式有误：请输入带主机名的 http:// 或 https:// URL。", error: true)
            return
        }
        view.endEditing(true)
        urlField.text = url.absoluteString
        UserDefaults.standard.set(url.absoluteString, forKey: "pip.webURL")
        // Loading is a deliberate user action (or the single initial launch load).
        // Snapshot ticks, PiP transitions, layout and viewport application never reload the page.
        webView.load(URLRequest(url: url))
    }

    @objc private func applyViewport() {
        guard let width = Int(widthField.text ?? ""), (240...1920).contains(width),
              let height = Int(heightField.text ?? ""), (160...1920).contains(height) else {
            setBrowserStatus("视口尺寸有误：宽需为 240–1920、高需为 160–1920 的整数。", error: true)
            return
        }
        view.endEditing(true)
        viewportView.viewportSize = CGSize(width: CGFloat(width), height: CGFloat(height))
        viewportView.setNeedsLayout()
        viewportView.layoutIfNeeded()
        UserDefaults.standard.set(width, forKey: "pip.viewportWidth")
        UserDefaults.standard.set(height, forKey: "pip.viewportHeight")
        pip.viewportDidChange()
        setBrowserStatus("网页视口已应用：\(width) × \(height) 点，当前页面状态已保留。")
    }

    @objc private func startPiP() {
        view.endEditing(true)
        view.layoutIfNeeded()
        onWillStartPictureInPicture?()
        pip.start()
    }

    @objc private func stopPiP() { pip.stop() }
    @objc private func dismissKeyboard() { view.endEditing(true) }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === urlField { openAddress() } else { textField.resignFirstResponder() }
        return true
    }

    private func setBrowserStatus(_ text: String, error: Bool = false) {
        browserStatus.text = text
        browserStatus.textColor = error ? .systemRed : .secondaryLabel
    }

    private func renderPiPState() {
        startButton.isEnabled = pip.canStart
        stopButton.isEnabled = pip.canStop
        pipStatus.text = pip.statusText
        captureStatus.text = [pip.captureStatus, pip.renderSizeText].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

extension PiPBrowserViewController: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        mainFrameHTTPError = nil
        setBrowserStatus("网页载入中…")
        pip.pageDidStartLoading()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let code = mainFrameHTTPError {
            setBrowserStatus("网页服务器返回 HTTP \(code)，下方显示服务器响应页面。", error: true)
        } else {
            setBrowserStatus("网页已载入：\(webView.url?.host ?? "")，下方可直接交互。")
        }
        if let url = webView.url { urlField.text = url.absoluteString }
        pip.pageDidFinishLoading()
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        if Self.validatedURL(url.absoluteString) != nil || url.absoluteString == "about:blank" {
            decisionHandler(.allow)
        } else {
            setBrowserStatus("此浏览器仅打开 http/https 网页链接。", error: true)
            decisionHandler(.cancel)
        }
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.isForMainFrame,
           let response = navigationResponse.response as? HTTPURLResponse,
           response.statusCode >= 400 {
            mainFrameHTTPError = response.statusCode
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        reportNavigationError(error)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        reportNavigationError(error)
    }

    private func reportNavigationError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        setBrowserStatus("网页载入失败：\(error.localizedDescription)", error: true)
        pip.pageDidFailLoading()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        setBrowserStatus("网页进程已结束，请点“打开”重新载入。", error: true)
        pip.pageDidFailLoading()
    }

    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil,
           let url = navigationAction.request.url, Self.validatedURL(url.absoluteString) != nil {
            webView.load(navigationAction.request)
        }
        return nil
    }
}
