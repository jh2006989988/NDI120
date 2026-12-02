import Foundation
import CoreImage
import CoreMedia
import CoreVideo
import ImageIO
import QuartzCore

// Both backends call this synchronously. There is no unbounded queue of retained
// capture buffers. A lock also serializes audio, video, stop, and NDI ownership.
final class VideoPipeline {
    private let lock = NSLock()
    private let configuration: StreamConfiguration
    private let store: SharedStore
    private let bridge = NDIBridge()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var pool: CVPixelBufferPool?
    private var dimensions: VideoDimensions?
    private var gate = FrameGate()
    private var snapshot = StreamSnapshot()
    private var running = false
    private var windowStart = CACurrentMediaTime()
    private var captured = 0
    private var submitted = 0
    private var firstPTS: Double?
    private var lastPTS: Double?
    private var totalSendMS = 0.0
    private var maxSendMS = 0.0

    init(configuration: StreamConfiguration, backend: String) throws {
        self.configuration = try configuration.validated()
        self.store = try SharedStore()
        snapshot.backend = backend
        snapshot.targetFPS = configuration.targetFPS
    }

    func start() throws {
        lock.lock(); defer { lock.unlock() }
        guard !running else { return }
        if let error = bridge.start(name: configuration.sourceName) {
            throw StreamError.message(error)
        }
        running = true
        snapshot.state = "running"
        snapshot.message = "正在发送真实采集帧"
        windowStart = CACurrentMediaTime()
        do { try publish() } catch { bridge.stop(); running = false; throw error }
    }

    func video(_ sample: CMSampleBuffer, orientation: CGImagePropertyOrientation = .up) throws {
        lock.lock(); defer { lock.unlock() }
        guard running, CMSampleBufferDataIsReady(sample),
              let input = CMSampleBufferGetImageBuffer(sample) else { return }
        try autoreleasepool {
            captured += 1
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            let seconds = CMTimeGetSeconds(pts)
            guard seconds.isFinite else {
                snapshot.skippedFrames += 1
                try publishIfDue()
                return
            }
            if firstPTS == nil { firstPTS = seconds }
            lastPTS = seconds
            guard gate.accepts(timestamp: seconds, fps: configuration.targetFPS) else {
                snapshot.skippedFrames += 1
                try publishIfDue()
                return
            }
            var image = CIImage(cvPixelBuffer: input).oriented(orientation)
            let bounds = image.extent
            let size = VideoDimensions.fit(width: Double(bounds.width), height: Double(bounds.height),
                                           longEdge: configuration.longEdge)
            let output = try outputBuffer(for: size)
            image = image.transformed(by: CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
                .transformed(by: CGAffineTransform(scaleX: CGFloat(size.width) / bounds.width,
                                                   y: CGFloat(size.height) / bounds.height))
            // Composite over black so BGRX never exposes undefined transparent pixels.
            image = image.composited(over: CIImage(color: .black))
            context.render(image, to: output,
                           bounds: CGRect(x: 0, y: 0, width: CGFloat(size.width), height: CGFloat(size.height)),
                           colorSpace: colorSpace)
            let begin = CACurrentMediaTime()
            guard bridge.send(pixelBuffer: output, presentationTime: pts,
                              framesPerSecond: Int32(configuration.targetFPS)) else {
                throw StreamError.message("NDI 视频提交失败。")
            }
            let elapsed = (CACurrentMediaTime() - begin) * 1000
            totalSendMS += elapsed
            maxSendMS = max(maxSendMS, elapsed)
            submitted += 1
            snapshot.submittedFrames += 1
            snapshot.width = size.width
            snapshot.height = size.height
            try publishIfDue()
        }
    }

    func audio(_ sample: CMSampleBuffer) throws {
        lock.lock(); defer { lock.unlock() }
        guard running, configuration.sendAppAudio else { return }
        if !bridge.sendAudio(sample) { snapshot.audioFailures += 1 }
        try publishIfDue()
    }

    func markPaused(_ paused: Bool) throws {
        lock.lock(); defer { lock.unlock() }
        guard running else { return }
        snapshot.state = paused ? "paused" : "running"
        snapshot.message = paused ? "系统已暂停共享" : "正在发送真实采集帧"
        gate.reset()
        try publish()
    }

    func stop(error: String? = nil) throws {
        lock.lock(); defer { lock.unlock() }
        bridge.stop()
        running = false
        pool = nil
        snapshot.state = error == nil ? "stopped" : "failed"
        snapshot.message = error ?? "投屏已结束"
        try updateWindow()
    }

    private func outputBuffer(for size: VideoDimensions) throws -> CVPixelBuffer {
        if dimensions != size || pool == nil {
            pool = nil
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: size.width,
                kCVPixelBufferHeightKey as String: size.height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:],
                kCVPixelBufferMetalCompatibilityKey as String: true
            ]
            var created: CVPixelBufferPool?
            guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &created) == kCVReturnSuccess,
                  let created else { throw StreamError.message("视频缓冲池创建失败。") }
            pool = created
            dimensions = size
        }
        var buffer: CVPixelBuffer?
        let limit = [kCVPixelBufferPoolAllocationThresholdKey as String: 3] as CFDictionary
        guard let pool,
              CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limit, &buffer) == kCVReturnSuccess,
              let buffer else { throw StreamError.message("视频缓冲池达到上限；请降低分辨率后重试。") }
        return buffer
    }

    private func publishIfDue() throws {
        if CACurrentMediaTime() - windowStart >= 1 { try updateWindow() }
    }

    private func updateWindow() throws {
        let now = CACurrentMediaTime()
        let elapsed = max(0.001, now - windowStart)
        snapshot.captureFPS = Double(captured) / elapsed
        snapshot.submittedFPS = Double(submitted) / elapsed
        if captured > 1, let firstPTS, let lastPTS, lastPTS > firstPTS {
            snapshot.sourceFPS = Double(captured - 1) / (lastPTS - firstPTS)
        } else { snapshot.sourceFPS = 0 }
        snapshot.meanSendMS = submitted == 0 ? 0 : totalSendMS / Double(submitted)
        snapshot.peakSendMS = maxSendMS
        captured = 0; submitted = 0; firstPTS = nil; lastPTS = nil
        totalSendMS = 0; maxSendMS = 0; windowStart = now
        try publish()
    }

    private func publish() throws {
        snapshot.receivers = Int(bridge.connectionCount())
        snapshot.updatedAt = Date()
        snapshot.thermalState = ProcessInfo.processInfo.thermalState.rawValue
        try store.writeSnapshot(snapshot)
    }
}
