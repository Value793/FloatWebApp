import AVFoundation
import AVKit
import CoreMedia
import UIKit
import WebKit

private final class CaptureDisplayLinkTarget: NSObject {
    weak var owner: WebPictureInPictureCoordinator?
    @objc func tick() { owner?.captureDisplayFrame() }
}

/// Owns the complete public-API sample-buffer PiP lifecycle.
/// UI, AVKit mutations and WebKit snapshots are confined to the main queue.
final class WebPictureInPictureCoordinator: NSObject {
    private enum Phase { case idle, preparing, starting, active, stopping }

    private weak var webView: WKWebView?
    private weak var sourceView: SampleBufferPreviewView?
    private var renderer: SnapshotFrameRenderer?
    private var controller: AVPictureInPictureController?
    private var possibleObservation: NSKeyValueObservation?
    private var notificationObservers: [NSObjectProtocol] = []
    private var timer: CADisplayLink?
    private let displayLinkTarget = CaptureDisplayLinkTarget()
    private var outstandingSnapshots: Set<Int> = []
    private var nextCaptureTime: CFTimeInterval = 0
    private var readinessTimeout: DispatchWorkItem?
    private var snapshotTimeout: DispatchWorkItem?
    private var phase = Phase.idle
    private var pageReady = false
    private var foreground = false
    private var snapshotInFlight = false
    private var snapshotGeneration = 0
    private var snapshotRequestID = 0
    private var snapshotTimedOut = false
    private var snapshotRecoveryUsed = false
    // A page/viewport/session change that arrives during takeSnapshot needs a
    // replacement request after the old callback finally returns.
    private var refreshRequested = false
    private var audioSessionActive = false
    private var isShutDown = false

    // AVKit may synchronously query its playback delegate. These queries need no UIKit.
    private let playbackLock = NSLock()
    private var playbackHasFrame = false
    private var playbackPaused = true

    let supported = AVPictureInPictureController.isPictureInPictureSupported()
    private(set) var statusText = "等待网页与画中画源就绪"
    private(set) var captureStatus = "尚无网页快照"
    private(set) var renderSizeText = ""
    var onStateChange: (() -> Void)?
    var onRestoreInterface: ((@escaping (Bool) -> Void) -> Void)?

    var canStart: Bool {
        supported && renderer != nil && pageReady && foreground && phase == .idle && !isShutDown
    }

    var canStop: Bool { phase != .idle && phase != .stopping }

    init(webView: WKWebView, sourceView: SampleBufferPreviewView) {
        self.webView = webView
        self.sourceView = sourceView
        super.init()
        precondition(Thread.isMainThread)
        foreground = UIApplication.shared.applicationState == .active
        guard supported else {
            statusText = "此设备的系统未提供画中画；仍可浏览网页"
            return
        }
        do {
            renderer = try SnapshotFrameRenderer(displayLayer: sourceView.sampleBufferLayer)
        } catch {
            statusText = "视频源初始化失败：\(error.localizedDescription)"
            return
        }
        let contentSource = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: sourceView.sampleBufferLayer,
            playbackDelegate: self
        )
        let pip = AVPictureInPictureController(contentSource: contentSource)
        pip.delegate = self
        pip.canStartPictureInPictureAutomaticallyFromInline = false
        pip.requiresLinearPlayback = true
        controller = pip
        possibleObservation = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) {
            [weak self] _, _ in
            // Defer even the initial KVO delivery until construction is complete.
            DispatchQueue.main.async { [weak self] in self?.tryStartIfReady() }
        }
        let center = NotificationCenter.default
        notificationObservers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.setForeground(true) })
        notificationObservers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.setForeground(false) })
        notificationObservers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
            if type == AVAudioSession.InterruptionType.began.rawValue {
                self?.stop(reason: "音频会话被系统中断，画中画已请求停止")
            }
        })
        notificationObservers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.stop(reason: "系统媒体服务已重置，请重新开始画中画")
        })
    }

    deinit {
        timer?.invalidate()
        readinessTimeout?.cancel()
        snapshotTimeout?.cancel()
        possibleObservation?.invalidate()
        notificationObservers.forEach { NotificationCenter.default.removeObserver($0) }
        if audioSessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func setForeground(_ active: Bool) {
        precondition(Thread.isMainThread)
        guard !isShutDown else { return }
        foreground = active
        if active {
            snapshotRecoveryUsed = false
            if phase == .active && !isPaused {
                startCaptureTimer()
                if snapshotTimedOut {
                    recoverTimedOutSnapshot()
                } else {
                    captureSnapshot()
                }
            } else if phase == .idle && pageReady {
                if snapshotTimedOut {
                    recoverTimedOutSnapshot()
                } else {
                    captureSnapshot(warmup: true)
                }
            }
        } else if phase == .preparing {
            finishSession(message: "准备已取消，请在前台重新开始画中画")
        } else if phase == .idle {
            stopCaptureTimer()
        }
        if !active && (phase == .active || phase == .starting) {
            captureStatus = "已进入后台：网页可能冻结，浮窗可能只保留最后一帧"
        }
        notifyState()
    }

    func pageDidStartLoading() {
        precondition(Thread.isMainThread)
        pageReady = false
        refreshRequested = false
        snapshotGeneration += 1 // Discard a callback for the previous page, without overlapping requests.
        captureStatus = "等待网页载入；已显示的快照会暂时保留"
        notifyState()
    }

    func pageDidFinishLoading() {
        precondition(Thread.isMainThread)
        pageReady = true
        guard supported, renderer != nil else {
            notifyState()
            return
        }
        if phase == .idle { statusText = "网页已载入，点“开始画中画”准备首帧" }
        refreshRequested = true
        captureSnapshot(warmup: phase == .idle)
        notifyState()
    }

    func pageDidFailLoading() {
        precondition(Thread.isMainThread)
        pageReady = false
        refreshRequested = false
        snapshotGeneration += 1
        captureStatus = "网页载入出错；当前画面可能仍是上一帧"
        if phase == .preparing {
            finishSession(message: "网页载入出错，请修正地址后重新开始")
        }
        notifyState()
    }

    func viewportDidChange() {
        precondition(Thread.isMainThread)
        snapshotGeneration += 1
        refreshRequested = true
        captureSnapshot(warmup: phase == .idle)
        notifyState()
    }

    func start() {
        precondition(Thread.isMainThread)
        guard canStart, let controller = controller else { return }
        guard sourceIsVisible else {
            statusText = "请保持 App 内的画中画源预览可见后重试"
            notifyState()
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
            try session.setActive(true)
            audioSessionActive = true
        } catch {
            statusText = "音频会话准备失败：\(error.localizedDescription)"
            notifyState()
            return
        }
        phase = .preparing
        statusText = "正在准备首帧并等待系统允许画中画…"
        updatePlayback(paused: false)
        renderer?.setPlaying(true)
        controller.invalidatePlaybackState()
        startCaptureTimer()
        refreshRequested = true
        captureSnapshot()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self = self, self.phase == .preparing else { return }
            self.finishSession(message: "系统尚未允许启动画中画，请检查系统画中画设置并重试")
        }
        readinessTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)
        notifyState()
        tryStartIfReady()
    }

    func stop(reason: String = "画中画已停止；网页保留在当前页面") {
        precondition(Thread.isMainThread)
        switch phase {
        case .idle:
            return
        case .preparing:
            finishSession(message: reason)
        case .starting, .active:
            phase = .stopping
            statusText = reason
            readinessTimeout?.cancel()
            readinessTimeout = nil
            stopCaptureTimer()
            // Keep the audio session and content source until AVKit finishes its transition.
            controller?.stopPictureInPicture()
            notifyState()
        case .stopping:
            break
        }
    }

    func shutdown() {
        precondition(Thread.isMainThread)
        guard !isShutDown else { return }
        isShutDown = true
        controller?.stopPictureInPicture()
        finishSession(message: "画中画已结束")
        possibleObservation?.invalidate()
        possibleObservation = nil
        notificationObservers.forEach { NotificationCenter.default.removeObserver($0) }
        notificationObservers.removeAll()
    }

    private var isPaused: Bool {
        playbackLock.lock()
        defer { playbackLock.unlock() }
        return playbackPaused
    }

    private var hasFrame: Bool {
        playbackLock.lock()
        defer { playbackLock.unlock() }
        return playbackHasFrame
    }

    private func updatePlayback(paused: Bool? = nil, hasFrame: Bool? = nil) {
        playbackLock.lock()
        if let paused = paused { playbackPaused = paused }
        if let hasFrame = hasFrame { playbackHasFrame = hasFrame }
        playbackLock.unlock()
    }

    private var sourceIsVisible: Bool {
        guard let view = sourceView, let window = view.window,
              !view.isHidden, view.alpha > 0, view.bounds.width > 0, view.bounds.height > 0 else {
            return false
        }
        return window.bounds.intersects(view.convert(view.bounds, to: window))
    }

    private func tryStartIfReady() {
        precondition(Thread.isMainThread)
        guard phase == .preparing, pageReady, hasFrame, sourceIsVisible,
              foreground, UIApplication.shared.applicationState == .active,
              let controller = controller, controller.isPictureInPicturePossible else { return }
        phase = .starting // Set before the call so synchronous callbacks cannot start it twice.
        readinessTimeout?.cancel()
        readinessTimeout = nil
        statusText = "系统正在启动画中画…"
        controller.startPictureInPicture()
        notifyState()
    }

    private func startCaptureTimer() {
        guard timer == nil, !isPaused else { return }
        displayLinkTarget.owner = self
        let link = CADisplayLink(target: displayLinkTarget, selector: #selector(CaptureDisplayLinkTarget.tick))
        let maximum = Float(UIScreen.main.maximumFramesPerSecond)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, maximum), maximum: maximum, preferred: maximum)
        link.add(to: .main, forMode: .common)
        timer = link
    }

    private func stopCaptureTimer() {
        timer?.invalidate()
        timer = nil
    }

    fileprivate func captureDisplayFrame() { captureSnapshot() }

    private func captureSnapshot(warmup: Bool = false) {
        precondition(Thread.isMainThread)
        guard !isShutDown, pageReady, !snapshotInFlight, outstandingSnapshots.count < 2,
              CACurrentMediaTime() >= nextCaptureTime,
              let webView = webView, let renderer = renderer,
              webView.bounds.width > 0, webView.bounds.height > 0 else { return }
        let live = phase == .preparing || phase == .starting || phase == .active
        guard (warmup && foreground) || (live && !isPaused && (foreground || phase == .active)) else {
            return
        }
        refreshRequested = false
        snapshotInFlight = true
        snapshotTimedOut = false
        snapshotRequestID += 1
        let requestID = snapshotRequestID
        outstandingSnapshots.insert(requestID)
        let generation = snapshotGeneration
        let viewport = webView.bounds.size
        let config = WKSnapshotConfiguration()
        config.rect = webView.bounds
        let output = SnapshotFrameRenderer.outputSize(for: viewport)
        config.snapshotWidth = NSNumber(value: Double(output.width / max(1, webView.contentScaleFactor)))
        let timeout = DispatchWorkItem { [weak self] in
            guard let self = self, self.snapshotInFlight, self.snapshotRequestID == requestID,
                  self.phase != .stopping else { return }
            // WKWebView snapshots cannot be cancelled; one replacement is allowed per foreground cycle.
            self.snapshotTimedOut = true
            self.captureStatus = "网页快照超时，正在尝试恢复刷新；浮窗暂显最后一帧"
            self.stopCaptureTimer()
            self.notifyState()
            if self.foreground && !self.snapshotRecoveryUsed {
                self.recoverTimedOutSnapshot()
            }
        }
        snapshotTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: timeout)
        webView.takeSnapshot(with: config) { [weak self] image, error in
            Self.onMain {
                guard let self = self else { return }
                self.outstandingSnapshots.remove(requestID)
                guard self.snapshotRequestID == requestID else { return }
                self.snapshotInFlight = false
                self.snapshotTimedOut = false
                self.snapshotTimeout?.cancel()
                self.snapshotTimeout = nil
                guard !self.isShutDown, self.phase != .stopping else { return }
                if self.phase == .active && !self.isPaused { self.startCaptureTimer() }
                guard generation == self.snapshotGeneration else {
                    if self.refreshRequested {
                        self.captureSnapshot(warmup: self.phase == .idle)
                    }
                    return
                }
                self.refreshRequested = false
                guard let image = image, error == nil else {
                    self.nextCaptureTime = CACurrentMediaTime() + 1
                    self.captureStatus = "网页快照失败：\(error?.localizedDescription ?? "系统未返回图像")；可能保留最后一帧"
                    if !self.foreground { self.stopCaptureTimer() }
                    self.notifyState()
                    return
                }
                do {
                    if try renderer.enqueue(image, viewport: viewport) {
                        let firstFrame = !self.hasFrame
                        self.updatePlayback(hasFrame: true)
                        if !self.foreground {
                            self.captureStatus = "后台快照已返回；系统仍可能冻结后续刷新"
                        } else if self.phase == .idle {
                            self.captureStatus = "源预览已更新；画中画按屏幕最高刷新节奏抓帧"
                        } else if self.isPaused {
                            self.captureStatus = "网页图像更新已暂停；当前源预览已保留"
                        } else {
                            self.captureStatus = "网页图像更新中（最高刷新节奏，实际受截图速度影响）"
                        }
                        if firstFrame { self.controller?.invalidatePlaybackState() }
                        if self.phase == .idle { self.statusText = "网页首帧就绪，可开始画中画" }
                        self.tryStartIfReady()
                        if self.phase == .active && self.foreground && !self.isPaused {
                            self.startCaptureTimer()
                        }
                    }
                } catch {
                    self.nextCaptureTime = CACurrentMediaTime() + 1
                    self.captureStatus = "网页图像转换失败：\(error.localizedDescription)"
                }
                self.notifyState()
            }
        }
    }

    private func recoverTimedOutSnapshot() {
        guard snapshotTimedOut, snapshotInFlight, !isShutDown, phase != .stopping,
              outstandingSnapshots.count < 2, !snapshotRecoveryUsed else { return }
        snapshotRequestID += 1
        snapshotInFlight = false
        snapshotTimedOut = false
        snapshotRecoveryUsed = true
        snapshotTimeout?.cancel()
        snapshotTimeout = nil
        refreshRequested = true
        captureSnapshot(warmup: phase == .idle)
    }

    private func finishSession(message: String) {
        precondition(Thread.isMainThread)
        phase = .idle
        snapshotRequestID += 1
        snapshotInFlight = false
        snapshotTimedOut = false
        snapshotRecoveryUsed = false
        refreshRequested = false
        snapshotGeneration += 1
        readinessTimeout?.cancel()
        readinessTimeout = nil
        snapshotTimeout?.cancel()
        snapshotTimeout = nil
        stopCaptureTimer()
        updatePlayback(paused: true, hasFrame: false)
        renderer?.releaseResources()
        controller?.invalidatePlaybackState()
        statusText = message
        captureStatus = "快照更新已停止；开始画中画时重新准备首帧"
        if audioSessionActive {
            do {
                try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                audioSessionActive = false
            } catch {
                // Keep ownership recorded so deinit can make another release attempt.
                statusText += "；音频会话释放出错：\(error.localizedDescription)"
            }
        }
        notifyState()
    }

    private func notifyState() { onStateChange?() }

    private static func onMain(_ action: @escaping () -> Void) {
        if Thread.isMainThread { action() } else { DispatchQueue.main.async(execute: action) }
    }
}

extension WebPictureInPictureCoordinator: AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {
        Self.onMain { [weak self] in
            guard let self = self, self.phase != .idle, self.phase != .stopping else { return }
            self.updatePlayback(paused: !playing)
            self.renderer?.setPlaying(playing)
            if playing {
                self.startCaptureTimer()
                if self.snapshotTimedOut { self.recoverTimedOutSnapshot() }
                else { self.captureSnapshot() }
            } else {
                self.stopCaptureTimer()
                self.captureStatus = "网页图像更新已暂停；网页本身仍可在 App 内交互"
            }
            pictureInPictureController.invalidatePlaybackState()
            self.notifyState()
        }
    }

    func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        // Live content has no seekable end; an empty source has no playable range.
        return hasFrame ? CMTimeRange(start: .zero, duration: .positiveInfinity) : .invalid
    }

    func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        return isPaused
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {
        Self.onMain { [weak self] in
            self?.renderSizeText = "系统浮窗渲染：\(newRenderSize.width) × \(newRenderSize.height)"
            // This is a system render size, not a reason to resize or reload WKWebView.
            self?.notifyState()
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping @Sendable () -> Void
    ) {
        // A live webpage has no seek operation. Always acknowledge the system request.
        completionHandler()
    }

    func pictureInPictureControllerShouldProhibitBackgroundAudioPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        // This source carries webpage images only, with no accompanying audio program.
        return true
    }
}

extension WebPictureInPictureCoordinator: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Self.onMain { [weak self] in
            guard let self = self else { return }
            if self.phase == .stopping || self.isShutDown {
                pictureInPictureController.stopPictureInPicture()
                return
            }
            self.phase = .active
            self.statusText = "画中画运行中；浮窗展示网页图像，交互请返回 App"
            self.notifyState()
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Self.onMain { [weak self] in
            self?.finishSession(message: "画中画启动失败：\(error.localizedDescription)")
        }
    }

    func pictureInPictureControllerWillStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Self.onMain { [weak self] in
            self?.phase = .stopping
            self?.stopCaptureTimer()
            self?.notifyState()
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Self.onMain { [weak self] in
            self?.finishSession(message: "画中画已停止；网页保留在当前页面")
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        Self.onMain { [weak self] in
            guard let restore = self?.onRestoreInterface else {
                completionHandler(false)
                return
            }
            restore(completionHandler)
        }
    }
}
