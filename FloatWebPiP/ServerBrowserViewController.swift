import UIKit
import AVKit
import Security

/// Remote sessions have their own browser state; they never copy local WKWebView cookies.
final class ServerBrowserViewController: UIViewController, AVPlayerViewControllerDelegate {
    var onWillConnect: (() -> Void)?
    private let endpoint = UITextField()
    private let apiKey = UITextField()
    private let address = UITextField()
    private let width = UITextField()
    private let height = UITextField()
    private let status = UILabel()
    private let connect = UIButton(type: .system)
    private let stop = UIButton(type: .system)
    private let playerController = AVPlayerViewController()
    private let network = URLSession(configuration: .default)
    private var task: URLSessionDataTask?
    private var itemObservation: NSKeyValueObservation?
    private var remote: RemoteSession?
    private var generation = UUID()
    private var pending = false
    private var audioActive = false
    private struct RemoteSession { let base: URL; let id: String; let token: String }
    private struct Created: Decodable { let id: String; let token: String; let playlistUrl: String; let expiresAt: String }
    private let keychainService = "com.yg.floatweb.pip.server"

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        configure(endpoint, name: "服务器地址", placeholder: "https://render.example.com")
        configure(apiKey, name: "服务器 API 密钥", placeholder: "API_TOKEN")
        configure(address, name: "远端网页地址", placeholder: "https://example.com")
        configure(width, name: "远端视口宽度", placeholder: "宽")
        configure(height, name: "远端视口高度", placeholder: "高")
        apiKey.isSecureTextEntry = true
        width.keyboardType = .numberPad
        height.keyboardType = .numberPad
        endpoint.text = UserDefaults.standard.string(forKey: "server.endpoint")
        apiKey.text = loadKey()
        address.text = UserDefaults.standard.string(forKey: "server.url") ?? "https://example.com"
        width.text = String(UserDefaults.standard.integer(forKey: "server.width").nonzero ?? 390)
        height.text = String(UserDefaults.standard.integer(forKey: "server.height").nonzero ?? 600)
        let title = UILabel()
        title.text = "服务器画中画"
        title.font = .boldSystemFont(ofSize: 23)
        connect.setTitle("连接并播放", for: .normal)
        connect.addTarget(self, action: #selector(startSession), for: .touchUpInside)
        stop.setTitle("停止并释放会话", for: .normal)
        stop.addTarget(self, action: #selector(stopSession), for: .touchUpInside)
        stop.isEnabled = false
        let sizes = UIStackView(arrangedSubviews: [width, height])
        sizes.axis = .horizontal
        sizes.spacing = 8
        sizes.distribution = .fillEqually
        let actions = UIStackView(arrangedSubviews: [connect, stop])
        actions.distribution = .fillEqually
        status.font = .systemFont(ofSize: 12)
        status.numberOfLines = 0
        status.text = "填写自有服务器，连接后点播放器中的画中画按钮。"
        let hint = UILabel()
        hint.text = "服务器独立打开网页并持续推流，登录和本地网页状态不共享。浮窗展示远端画面；延迟取决于编码和网络。服务器会话到期后需重新连接，停止会释放资源。API 密钥保存在本机钥匙串。"
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabel
        hint.numberOfLines = 0
        playerController.allowsPictureInPicturePlayback = true
        playerController.canStartPictureInPictureAutomaticallyFromInline = false
        playerController.delegate = self
        addChild(playerController)
        let stack = UIStackView(arrangedSubviews: [title, endpoint, apiKey, address, sizes, actions, status, playerController.view, hint])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        playerController.didMove(toParent: self)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])
        playerController.view.heightAnchor.constraint(greaterThanOrEqualToConstant: 100).isActive = true
    }

    private func configure(_ field: UITextField, name: String, placeholder: String) {
        field.accessibilityLabel = name
        field.placeholder = placeholder
        field.borderStyle = .roundedRect
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.keyboardType = .URL
        field.font = .systemFont(ofSize: 14)
        let toolbar = UIToolbar()
        toolbar.items = [UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), UIBarButtonItem(title: "完成", style: .done, target: self, action: #selector(endEditing))]
        toolbar.sizeToFit()
        field.inputAccessoryView = toolbar
    }

    private func webURL(_ text: String) -> URL? {
        guard let c = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(c.scheme?.lowercased() ?? ""),
              let host = c.host, !host.isEmpty, c.user == nil, c.password == nil,
              (c.path.isEmpty || c.path == "/"), c.fragment == nil, c.query == nil else { return nil }
        if let port = c.port, !(1...65535).contains(port) { return nil }
        return c.url
    }

    @objc private func endEditing() { view.endEditing(true) }

    @objc private func startSession() {
        guard !pending, remote == nil else { return }
        endEditing()
        guard let base = webURL(endpoint.text ?? ""),
              let target = URL(string: (address.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(target.scheme?.lowercased() ?? ""), target.host != nil,
              target.user == nil, target.password == nil,
              let w = Int(width.text ?? ""), let h = Int(height.text ?? ""),
              (240...1920).contains(w), (240...1920).contains(h), w % 2 == 0, h % 2 == 0, w * h <= 2073600,
              let key = apiKey.text, !key.isEmpty else {
            status.text = "检查服务器地址、API 密钥和网页 URL；宽高须为 240–1920 的偶数，总面积最多 2073600。"
            return
        }
        endEditing()
        UserDefaults.standard.set(base.absoluteString, forKey: "server.endpoint")
        UserDefaults.standard.set(target.absoluteString, forKey: "server.url")
        UserDefaults.standard.set(w, forKey: "server.width")
        UserDefaults.standard.set(h, forKey: "server.height")
        guard saveKey(key) else { status.text = "钥匙串保存失败，请解锁设备后重试。"; return }
        onWillConnect?()
        let ticket = UUID()
        generation = ticket
        pending = true
        connect.isEnabled = false
        // Creation may have reached the server even if transport is cancelled.
        // Keep this request alive so a late response can release its session.
        stop.isEnabled = true
        status.text = "服务器正在打开网页并准备视频流…"
        var request = URLRequest(url: base.appendingPathComponent("sessions"))
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["url": target.absoluteString, "width": w, "height": h])
        task = network.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let created = data.flatMap { try? JSONDecoder().decode(Created.self, from: $0) }
                let ok = (response as? HTTPURLResponse)?.statusCode == 201
                if ticket != self.generation {
                    if ok, let created = created { self.release(RemoteSession(base: base, id: created.id, token: created.token)) }
                    return
                }
                self.task = nil
                self.pending = false
                guard ok, let result = created else {
                    self.connect.isEnabled = true
                    self.stop.isEnabled = false
                    self.status.text = "连接失败：\(error?.localizedDescription ?? "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")。可重新连接；失联会话由服务器 TTL 回收。"
                    return
                }
                let session = RemoteSession(base: base, id: result.id, token: result.token)
                guard let stream = URL(string: result.playlistUrl),
                      stream.scheme == base.scheme, stream.host == base.host, stream.port == base.port else {
                    self.release(session)
                    self.connect.isEnabled = true
                    self.stop.isEnabled = false
                    self.status.text = "服务器返回的流地址与配置地址不同，请检查 PUBLIC_BASE_URL。"
                    return
                }
                self.remote = session
                self.play(stream, expires: result.expiresAt)
            }
        }
        task?.resume()
    }

    private func play(_ url: URL, expires: String) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
            audioActive = true
        } catch {
            stopSession()
            status.text = "播放会话初始化失败：\(error.localizedDescription)"
            return
        }
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 3
        itemObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self = self, self.playerController.player?.currentItem === item else { return }
                if item.status == .failed {
                    self.stopSession()
                    self.status.text = "视频流中断，请检查网络或会话是否到期，再重新连接。"
                } else if item.status == .readyToPlay {
                    self.status.text = "远端画面已就绪，点播放器画中画按钮。到期：\(expires)"
                }
            }
        }
        playerController.player = AVPlayer(playerItem: item)
        status.text = "已连接，正在缓冲视频流… 到期：\(expires)"
        playerController.player?.play()
    }

    @objc private func stopSession() {
        generation = UUID()
        // Do not abort creation: its late successful response must be deleted.
        itemObservation = nil
        playerController.player?.pause()
        playerController.player = nil
        if let remote = remote { release(remote) }
        remote = nil
        pending = false
        connect.isEnabled = true
        stop.isEnabled = false
        if audioActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            audioActive = false
        }
        status.text = "已停止播放并请求释放会话；网络中断时由服务器 TTL 回收。"
    }

    private func release(_ session: RemoteSession) {
        var request = URLRequest(url: session.base.appendingPathComponent("sessions").appendingPathComponent(session.id))
        request.httpMethod = "DELETE"
        request.timeoutInterval = 15
        request.setValue("Bearer \(session.token)", forHTTPHeaderField: "Authorization")
        network.dataTask(with: request).resume()
    }

    func shutdown() { stopSession() }

    func playerViewController(_ playerViewController: AVPlayerViewController,
                              restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        tabBarController?.selectedViewController = self
        view.window?.makeKeyAndVisible()
        completionHandler(view.window != nil)
    }

    private func loadKey() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService, kSecAttrAccount as String: "api-token",
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func saveKey(_ key: String) -> Bool {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService, kSecAttrAccount as String: "api-token"]
        let data = Data(key.utf8)
        let result = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if result == errSecSuccess { return true }
        guard result == errSecItemNotFound else { return false }
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }
}

private extension Int {
    var nonzero: Int? { self == 0 ? nil : self }
}
