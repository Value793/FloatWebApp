import AVFoundation
import CoreMedia
import CoreVideo
import UIKit
import WebKit

/// A real, visible inline source. AVKit receives this view's backing layer.
final class SampleBufferPreviewView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }

    var sampleBufferLayer: AVSampleBufferDisplayLayer {
        // layerClass guarantees the backing layer's type.
        return layer as! AVSampleBufferDisplayLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        sampleBufferLayer.videoGravity = .resizeAspect
        layer.cornerRadius = 8
        layer.masksToBounds = true
        isAccessibilityElement = true
        accessibilityLabel = "画中画源预览"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// Keeps a configurable logical WKWebView viewport interactive while fitting it on screen.
final class WebViewportView: UIView {
    let webView: WKWebView
    var viewportSize = CGSize(width: 390, height: 600) {
        didSet { setNeedsLayout() }
    }

    init(webView: WKWebView) {
        self.webView = webView
        super.init(frame: .zero)
        backgroundColor = .secondarySystemBackground
        clipsToBounds = true
        layer.cornerRadius = 10
        addSubview(webView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = min(bounds.width / viewportSize.width, bounds.height / viewportSize.height)
        // Bounds, rather than a reload or injected JavaScript, define the webpage viewport.
        webView.transform = .identity
        webView.bounds = CGRect(origin: .zero, size: viewportSize)
        webView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        webView.transform = CGAffineTransform(scaleX: scale, y: scale)
    }
}

/// Converts snapshots to a timed BGRA video stream. All entry points run on the main thread.
final class SnapshotFrameRenderer {
    enum RenderError: LocalizedError {
        case coreMedia(String, OSStatus)
        case bitmapContext

        var errorDescription: String? {
            switch self {
            case let .coreMedia(operation, status):
                return "\(operation)失败（\(status)）"
            case .bitmapContext:
                return "创建网页图像上下文失败"
            }
        }
    }

    private let displayLayer: AVSampleBufferDisplayLayer
    private var timebase: CMTimebase?
    private var pixelBufferPool: CVPixelBufferPool?
    private var poolSize = CGSize.zero
    private var formatDescription: CMVideoFormatDescription?

    init(displayLayer: AVSampleBufferDisplayLayer) throws {
        self.displayLayer = displayLayer
        var clockTimebase: CMTimebase?
        let status = CMTimebaseCreateWithSourceClock(
            allocator: kCFAllocatorDefault,
            sourceClock: CMClockGetHostTimeClock(),
            timebaseOut: &clockTimebase
        )
        guard status == noErr, let clockTimebase = clockTimebase else {
            throw RenderError.coreMedia("创建视频时钟", status)
        }
        timebase = clockTimebase
        displayLayer.controlTimebase = clockTimebase
        setPlaying(false)
    }

    func setPlaying(_ playing: Bool) {
        precondition(Thread.isMainThread)
        guard let timebase = timebase else { return }
        if playing {
            CMTimebaseSetTime(timebase, time: CMClockGetTime(CMClockGetHostTimeClock()))
        }
        CMTimebaseSetRate(timebase, rate: playing ? 1 : 0)
    }

    static func outputSize(for viewport: CGSize) -> CGSize {
        let scale = min(1, 1024 / max(viewport.width, viewport.height))
        // Even dimensions keep the video presentation friendly to hardware renderers.
        let width = max(2, Int(viewport.width * scale) / 2 * 2)
        let height = max(2, Int(viewport.height * scale) / 2 * 2)
        return CGSize(width: CGFloat(width), height: CGFloat(height))
    }

    /// Returns false for backpressure; a full queue must not accumulate more snapshots.
    func enqueue(_ image: UIImage, viewport: CGSize) throws -> Bool {
        precondition(Thread.isMainThread)
        if displayLayer.status == .failed {
            displayLayer.flush()
        }
        guard displayLayer.isReadyForMoreMediaData else { return false }
        let size = Self.outputSize(for: viewport)
        if pixelBufferPool == nil || poolSize != size {
            displayLayer.flush() // Keep the previous displayed image during a size change.
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height),
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
            ]
            var pool: CVPixelBufferPool?
            let status = CVPixelBufferPoolCreate(
                kCFAllocatorDefault, nil, attributes as CFDictionary, &pool
            )
            guard status == kCVReturnSuccess, let pool = pool else {
                throw RenderError.coreMedia("创建图像缓冲池", status)
            }
            pixelBufferPool = pool
            poolSize = size
            formatDescription = nil
        }
        guard let pool = pixelBufferPool else { return false }
        var buffer: CVPixelBuffer?
        let allocationLimit = [kCVPixelBufferPoolAllocationThresholdKey as String: 4] as CFDictionary
        let allocation = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(
            kCFAllocatorDefault, pool, allocationLimit, &buffer
        )
        if allocation == kCVReturnWouldExceedAllocationThreshold { return false }
        guard allocation == kCVReturnSuccess, let buffer = buffer else {
            throw RenderError.coreMedia("分配图像缓冲", allocation)
        }
        let lockStatus = CVPixelBufferLockBaseAddress(buffer, [])
        guard lockStatus == kCVReturnSuccess else {
            throw RenderError.coreMedia("锁定图像缓冲", lockStatus)
        }
        do {
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            guard let base = CVPixelBufferGetBaseAddress(buffer),
                  let context = CGContext(
                    data: base,
                    width: Int(size.width),
                    height: Int(size.height),
                    bitsPerComponent: 8,
                    bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
                        | CGImageAlphaInfo.premultipliedFirst.rawValue
                  ) else { throw RenderError.bitmapContext }
            let rect = CGRect(origin: .zero, size: size)
            context.setFillColor(UIColor.white.cgColor)
            context.fill(rect)
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(context)
            image.draw(in: rect)
            UIGraphicsPopContext()
        }
        if formatDescription == nil {
            let status = CMVideoFormatDescriptionCreateForImageBuffer(
                allocator: kCFAllocatorDefault,
                imageBuffer: buffer,
                formatDescriptionOut: &formatDescription
            )
            guard status == noErr else {
                throw RenderError.coreMedia("创建视频格式", status)
            }
        }
        guard let format = formatDescription else { return false }
        var timing = CMSampleTimingInfo(
            duration: .invalid, // Live snapshots have variable spacing; display immediately.
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: buffer,
            formatDescription: format,
            sampleTiming: &timing,
            sampleBufferOut: &sample
        )
        guard status == noErr, let sample = sample else {
            throw RenderError.coreMedia("创建视频帧", status)
        }
        // A warm-up or paused preview also needs its first image displayed immediately.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let attachment = unsafeBitCast(
                CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self
            )
            CFDictionarySetValue(
                attachment,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        displayLayer.enqueue(sample)
        if displayLayer.status == .failed {
            if let layerError = displayLayer.error { throw layerError }
            throw RenderError.bitmapContext
        }
        return true
    }

    func releaseResources() {
        precondition(Thread.isMainThread)
        setPlaying(false)
        displayLayer.flush() // Preserve the last displayed image; release queued frames.
        pixelBufferPool = nil
        formatDescription = nil
        poolSize = .zero
    }
}
