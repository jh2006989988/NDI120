import Foundation

struct StreamConfiguration: Codable, Equatable, Sendable {
    var sourceName = "NDI120"
    var targetFPS = 120
    var longEdge = 1280
    var sendAppAudio = true

    func validated() throws -> Self {
        let clean = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalid = CharacterSet(charactersIn: "\\/:*?\"<>|")
        guard !clean.isEmpty, clean.utf8.count <= 100,
              clean.rangeOfCharacter(from: invalid) == nil else {
            throw StreamError.message("源名称需为 1–100 字节，并避开 \\ / : * ? \" < > |。")
        }
        guard [30, 60, 120].contains(targetFPS), [1280, 1920].contains(longEdge) else {
            throw StreamError.message("请选择有效的帧率与分辨率。")
        }
        var result = self
        result.sourceName = clean
        return result
    }
}

enum StreamError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
}

struct StreamSnapshot: Codable, Sendable {
    var sessionID = UUID().uuidString
    var state = "idle"
    var backend = ""
    var message = "就绪"
    var updatedAt = Date()
    var targetFPS = 120
    var captureFPS = 0.0
    var submittedFPS = 0.0
    var sourceFPS = 0.0
    var skippedFrames: Int64 = 0
    var submittedFrames: Int64 = 0
    var audioFailures: Int64 = 0
    var receivers = 0
    var width = 0
    var height = 0
    var meanSendMS = 0.0
    var peakSendMS = 0.0
    var thermalState = 0
}

// Use sample PTS for pacing, a monotonic wall clock for throughput statistics.
// An accumulated deadline tolerates timestamp jitter without halving 119.88 fps.
struct FrameGate {
    private var deadline: Double?
    private var previous: Double?

    mutating func reset() { deadline = nil; previous = nil }

    mutating func accepts(timestamp: Double, fps: Int) -> Bool {
        guard timestamp.isFinite, fps > 0 else { return false }
        let step = 1.0 / Double(fps)
        if let previous, timestamp <= previous {
            if timestamp < previous - 1.0 { reset() } else { return false }
        }
        previous = timestamp
        guard let due = deadline else { deadline = timestamp + step; return true }
        guard timestamp + step * 0.02 >= due else { return false }
        if timestamp - due > step * 3 {
            deadline = timestamp + step
        } else {
            deadline = due + step
        }
        return true
    }
}

struct VideoDimensions: Equatable {
    let width: Int
    let height: Int

    static func fit(width: Double, height: Double, longEdge: Int) -> Self {
        let ratio = min(1, Double(longEdge) / max(width, height))
        return Self(width: max(2, Int(width * ratio) / 2 * 2),
                    height: max(2, Int(height * ratio) / 2 * 2))
    }
}
