import ReplayKit
import ImageIO
import os

final class SampleHandler: RPBroadcastSampleHandler {
    private var pipeline: VideoPipeline?
    private let log = Logger(subsystem: "NDI120", category: "Broadcast")

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        do {
            let configuration = try SharedStore().loadConfiguration()
            let pipeline = try VideoPipeline(configuration: configuration, backend: "ReplayKit")
            try pipeline.start()
            self.pipeline = pipeline
        } catch { finish(error) }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer,
                                      with sampleBufferType: RPSampleBufferType) {
        do {
            switch sampleBufferType {
            case .video:
                let raw = (CMGetAttachment(sampleBuffer,
                    key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber)?.uint32Value
                let orientation = raw.flatMap { CGImagePropertyOrientation(rawValue: $0) } ?? .up
                try pipeline?.video(sampleBuffer, orientation: orientation)
            case .audioApp: try pipeline?.audio(sampleBuffer)
            case .audioMic: break
            @unknown default: break
            }
        } catch { finish(error) }
    }

    override func broadcastPaused() {
        do { try pipeline?.markPaused(true) } catch { finish(error) }
    }

    override func broadcastResumed() {
        do { try pipeline?.markPaused(false) } catch { finish(error) }
    }

    override func broadcastFinished() {
        do { try pipeline?.stop() }
        catch { log.error("结束时写入统计失败：\(error.localizedDescription, privacy: .public)") }
        pipeline = nil
    }

    private func finish(_ error: Error) {
        var message = error.localizedDescription
        do {
            if let pipeline { try pipeline.stop(error: message) }
            else {
                var status = StreamSnapshot()
                status.state = "failed"
                status.backend = "ReplayKit"
                status.message = message
                try SharedStore().writeSnapshot(status)
            }
        } catch { message += "；统计写入失败：" + error.localizedDescription }
        pipeline = nil
        finishBroadcastWithError(StreamError.message(message))
    }
}
