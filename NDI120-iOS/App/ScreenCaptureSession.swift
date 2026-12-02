#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
import CoreMedia
import CoreVideo
import Foundation
import os

@available(iOS 27.0, *)
final class ScreenCaptureSession: NSObject, SCContentSharingPickerObserver, SCStreamDelegate, SCStreamOutput {
    private let configuration: StreamConfiguration
    private let pipeline: VideoPipeline
    private let sampleQueue = DispatchQueue(label: "NDI120.capture", qos: .userInteractive)
    private var stream: SCStream?
    private var observing = false
    private var stopping = false
    var onStarted: (() -> Void)?
    var onFailure: ((String) -> Void)?
    var onEnd: (() -> Void)?

    init(configuration: StreamConfiguration) throws {
        self.configuration = configuration
        self.pipeline = try VideoPipeline(configuration: configuration, backend: "ScreenCaptureKit")
        super.init()
    }

    @MainActor
    func presentPicker() {
        let picker = SCContentSharingPicker.shared
        picker.add(self)
        observing = true
        picker.isActive = true
        picker.present()
    }

    @MainActor
    func stop() async {
        guard !stopping else { return }
        stopping = true
        do {
            if let stream { try await stream.stopCapture() }
            try pipeline.stop()
            endPicker()
            onEnd?()
        } catch { fail(error) }
    }

    @MainActor
    private func start(filter: SCContentFilter) async {
        guard !stopping else { return }
        do {
            if let stream { try await stream.updateContentFilter(filter); return }
            let options = SCStreamConfiguration()
            let pixels = filter.contentRect.size
            let scale = Double(filter.pointPixelScale)
            let size = VideoDimensions.fit(width: max(2, Double(pixels.width) * scale),
                                           height: max(2, Double(pixels.height) * scale),
                                           longEdge: configuration.longEdge)
            // iOS exposes width/height and audio settings. Cadence, pixelFormat,
            // queueDepth and aspect controls are macOS-only in Apple documentation.
            options.width = size.width
            options.height = size.height
            options.capturesAudio = configuration.sendAppAudio
            options.sampleRate = 48000
            options.channelCount = 2
            let capture = SCStream(filter: filter, configuration: options, delegate: self)
            try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
            if configuration.sendAppAudio {
                try capture.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
            }
            try pipeline.start()
            stream = capture
            try await capture.startCapture()
            if stopping { try await capture.stopCapture(); return }
            onStarted?()
        } catch { fail(error) }
    }

    @MainActor
    private func endPicker() {
        if observing {
            SCContentSharingPicker.shared.remove(self)
            SCContentSharingPicker.shared.isActive = false
            observing = false
        }
        stream = nil
    }

    @MainActor
    private func fail(_ error: Error) {
        stopping = true
        var message = error.localizedDescription
        do { try pipeline.stop(error: message) }
        catch { message += "；统计写入失败：" + error.localizedDescription }
        let activeStream = stream
        endPicker()
        // Always stop capture if pipeline processing failed after a successful start.
        if let activeStream {
            Task {
                do { try await activeStream.stopCapture() }
                catch { Logger(subsystem: "NDI120", category: "Capture").error("清理采集流失败：\(error.localizedDescription, privacy: .public)") }
            }
        }
        onFailure?(message)
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker,
                              didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor [weak self] in await self?.start(filter: filter) }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor [weak self] in
            guard let self, self.stream == nil else { return }
            self.endPicker()
            self.onEnd?()
        }
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor [weak self] in self?.fail(error) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, !self.stopping else { return }
            self.fail(error)
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer,
                of type: SCStreamOutputType) {
        do {
            switch type {
            case .screen:
                guard sample.isValid else { return }
                if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]],
                   let value = attachments.first?[.status] as? Int,
                   let status = SCFrameStatus(rawValue: value), status != .complete { return }
                try pipeline.video(sample)
            case .audio: try pipeline.audio(sample)
            default: break
            }
        } catch {
            Task { @MainActor [weak self] in self?.fail(error) }
        }
    }
}
#endif
