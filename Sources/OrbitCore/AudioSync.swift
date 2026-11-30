@preconcurrency import AVFoundation
import os

/// Measures exactly where the camera clip sits on the screen recording's timeline by matching
/// the mic audio both files carry. Start callbacks alone are off by a camera's startup latency
/// (often 0.1–0.3 s), enough for lips to visibly trail the voice.
public enum AudioSync {
    private static let log = Logger(subsystem: "dev.orbit.Orbit", category: "AudioSync")
    private static let sampleRate = 8_000.0
    /// How far from the callback estimate the true offset can be.
    private static let searchRadius = 1.0
    /// Length of the excerpt matched; the loudest stretch of the camera audio is used.
    private static let window = 8.0
    /// Only the start of a long recording is read; one good match is enough.
    private static let analyzedCameraSeconds = 120.0

    /// - Parameter estimate: offset from the start callbacks (screen time at which camera time 0 occurs).
    /// - Returns: the measured offset, or `nil` when it can't be measured confidently (e.g. silence).
    public static func measureOffset(screen: URL, camera: URL, estimate: Double) async -> Double? {
        do {
            let probe = try await samples(of: camera, seconds: analyzedCameraSeconds)
            let reference = try await samples(of: screen, seconds: analyzedCameraSeconds + max(estimate, 0) + searchRadius + 1)
            let match = await Task.detached(priority: .userInitiated) { () -> AudioAlignment.Match? in
                AudioAlignment.align(
                    reference: reference,
                    probe: probe,
                    sampleRate: sampleRate,
                    expectedOffset: estimate,
                    searchRadius: searchRadius,
                    window: window
                )
            }.value
            guard let match else {
                log.info("No confident audio match; keeping the callback offset \(estimate)")
                return nil
            }
            log.info("Camera offset \(match.offset) (callbacks said \(estimate), confidence \(match.confidence))")
            return match.offset
        } catch {
            log.error("Audio sync failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Mono samples of all the file's audio mixed together, at `sampleRate`, where index 0 is the
    /// start of the file's video (the time the editor treats as 0). Gaps are filled with silence.
    private static func samples(of url: URL, seconds: Double) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else { return [] }
        let videoStart = try await asset.loadTracks(withMediaType: .video).first?.load(.timeRange).start ?? .zero

        return try await Task.detached(priority: .userInitiated) { () throws -> [Float] in
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            reader.add(output)
            reader.timeRange = CMTimeRange(start: videoStart, duration: CMTime(seconds: seconds, preferredTimescale: 600))
            guard reader.startReading() else { throw reader.error ?? AudioSyncError.unreadable(url) }

            var result = [Float](repeating: 0, count: Int(seconds * sampleRate))
            while let buffer = output.copyNextSampleBuffer() {
                let count = CMSampleBufferGetNumSamples(buffer)
                guard count > 0, let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
                let start = Int(((CMSampleBufferGetPresentationTimeStamp(buffer) - videoStart).seconds * sampleRate).rounded())
                var chunk = [Float](repeating: 0, count: count)
                let status = chunk.withUnsafeMutableBytes { bytes in
                    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count, destination: bytes.baseAddress!)
                }
                guard status == kCMBlockBufferNoErr else { continue }
                let from = max(start, 0)
                let to = min(start + count, result.count)
                if to > from {
                    result.replaceSubrange(from..<to, with: chunk[(from - start)..<(to - start)])
                }
            }
            if reader.status == .failed { throw reader.error ?? AudioSyncError.unreadable(url) }
            return result
        }.value
    }
}

enum AudioSyncError: LocalizedError {
    case unreadable(URL)

    var errorDescription: String? {
        switch self {
        case .unreadable(let url): "Couldn’t read the audio in “\(url.lastPathComponent)”."
        }
    }
}
