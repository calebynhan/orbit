@preconcurrency import AVFoundation
import XCTest
@testable import OrbitCore

/// End-to-end lip sync check without a camera: writes a screen file and a camera file the way a
/// recording does (video plus the same voice in each, the camera's offset by a known amount and
/// its audio starting a moment after its video, as a mic warming up does), then checks that
/// `AudioSync` places the camera clip where the voice says it belongs.
final class AudioSyncTests: XCTestCase {
    private static let rate = 16_000.0
    /// The voice covers screen time -2...10 s, so a camera that started early still hears it.
    private static let voiceStart = -2.0
    private static let fullVoice = makeVoice(seconds: 12)

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testCameraStartingAfterScreen() async throws {
        try await assertSync(trueOffset: 0.237, callbackError: 0.15)
    }

    func testCameraStartingBeforeScreen() async throws {
        try await assertSync(trueOffset: -0.31, callbackError: -0.2)
    }

    func testCallbacksAlreadyRight() async throws {
        try await assertSync(trueOffset: 0.08, callbackError: 0)
    }

    func testNoVoiceKeepsTheEstimate() async throws {
        let screen = folder.appendingPathComponent("screen.mov")
        let camera = folder.appendingPathComponent("camera.mov")
        try await Self.writeMovie(to: screen, duration: 6, audioStart: 0, audio: [Float](repeating: 0, count: Int(6 * Self.rate)))
        try await Self.writeMovie(to: camera, duration: 5, audioStart: 0.04, audio: [Float](repeating: 0, count: Int(5 * Self.rate)))
        let measured = await AudioSync.measureOffset(screen: screen, camera: camera, estimate: 0.2)
        XCTAssertNil(measured, "silence must not produce a made-up offset")
    }

    // MARK: Helpers

    /// - Parameters:
    ///   - trueOffset: screen time at which camera time 0 really occurs.
    ///   - callbackError: how far the start callbacks' guess is off (positive = they report too late).
    private func assertSync(trueOffset: Double, callbackError: Double, file: StaticString = #filePath, line: UInt = #line) async throws {
        let screen = folder.appendingPathComponent("screen.mov")
        let camera = folder.appendingPathComponent("camera.mov")
        let screenDuration = 8.0
        let cameraDuration = 7.0
        let micWarmUp = 0.04

        try await Self.writeMovie(to: screen, duration: screenDuration, audioStart: 0, audio: Self.voice(from: 0, seconds: screenDuration))
        // Camera time t hears the voice at screen time t + trueOffset, with a little hiss of its own.
        let heard = Self.voice(from: trueOffset + micWarmUp, seconds: cameraDuration - micWarmUp)
        let hiss = Self.noise(count: heard.count, seed: 42)
        try await Self.writeMovie(
            to: camera,
            duration: cameraDuration,
            audioStart: micWarmUp,
            audio: zip(heard, hiss).map { $0 + 0.1 * $1 }
        )

        let measured = await AudioSync.measureOffset(screen: screen, camera: camera, estimate: trueOffset + callbackError)
        let offset = try XCTUnwrap(measured, "no confident match", file: file, line: line)
        // A frame at 60 fps is 16.7 ms; lip sync errors under ~20 ms are invisible. Demand far better.
        XCTAssertEqual(offset, trueOffset, accuracy: 0.002, file: file, line: line)
    }

    /// Speech-like: bursts of noise ("syllables") of varying length and loudness with short gaps.
    private static func makeVoice(seconds: Double) -> [Float] {
        let count = Int(seconds * rate)
        let carrier = noise(count: count, seed: 7)
        var envelope = [Float](repeating: 0, count: count)
        var i = 0
        var syllable = 0
        while i < count {
            let on = Int(rate * (0.12 + 0.03 * Double(syllable % 5)))
            let off = Int(rate * (0.05 + 0.02 * Double(syllable % 3)))
            let loudness = Float(0.3 + 0.15 * Double(syllable % 4))
            for j in i..<min(i + on, count) { envelope[j] = loudness }
            i += on + off
            syllable += 1
        }
        return zip(carrier, envelope).map { $0 * $1 }
    }

    /// The voice from screen time `start`, `seconds` long.
    private static func voice(from start: Double, seconds: Double) -> [Float] {
        let first = Int(((start - voiceStart) * rate).rounded())
        return Array(fullVoice[first..<(first + Int(seconds * rate))])
    }

    private static func noise(count: Int, seed: UInt64) -> [Float] {
        var state = seed
        return (0..<count).map { _ in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Float(Int64(bitPattern: state >> 1) % 2001) / 1000 - 1
        }
    }

    /// A QuickTime movie with a tiny uncompressed video track from time 0 and a mono float audio
    /// track starting at `audioStart`. Nothing is encoded: CI's virtual Macs have no working video
    /// encoder, and a stalled video track holds the audio track up with it.
    private static func writeMovie(to url: URL, duration: Double, audioStart: Double, audio: [Float]) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)

        let size = 16
        var pixelBuffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, size, size, kCVPixelFormatType_422YpCbCr8, nil, &pixelBuffer)
        let frame = try XCTUnwrap(pixelBuffer)
        var videoFormatOut: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: frame, formatDescriptionOut: &videoFormatOut)
        let videoFormat = try XCTUnwrap(videoFormatOut)
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: videoFormat)
        videoInput.expectsMediaDataInRealTime = false

        var asbd = AudioStreamBasicDescription(
            mSampleRate: rate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var format: CMAudioFormatDescription?
        let formatStatus = CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil,
            magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format
        )
        let audioFormat = try XCTUnwrap(formatStatus == noErr ? format : nil)
        let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: audioFormat)
        audioInput.expectsMediaDataInRealTime = false

        guard writer.canAdd(videoInput), writer.canAdd(audioInput) else { throw FixtureError("writer refused an input") }
        writer.add(videoInput)
        writer.add(audioInput)
        guard writer.startWriting() else { throw writer.error ?? FixtureError("couldn’t start writing") }
        writer.startSession(atSourceTime: .zero)

        let fps = 30
        let frameCount = Int(duration * Double(fps))

        let chunk = Int(rate / 10)
        let chunks = stride(from: 0, to: audio.count, by: chunk).map { start in
            (start, Array(audio[start..<min(start + chunk, audio.count)]))
        }

        var nextFrame = 0
        var nextChunk = 0
        var lastProgress = Date()
        while nextFrame < frameCount || nextChunk < chunks.count {
            var progressed = false
            if nextFrame < frameCount, videoInput.isReadyForMoreMediaData {
                var timing = CMSampleTimingInfo(
                    duration: CMTime(value: 1, timescale: CMTimeScale(fps)),
                    presentationTimeStamp: CMTime(value: CMTimeValue(nextFrame), timescale: CMTimeScale(fps)),
                    decodeTimeStamp: .invalid
                )
                var sample: CMSampleBuffer?
                CMSampleBufferCreateReadyWithImageBuffer(
                    allocator: nil, imageBuffer: frame, formatDescription: videoFormat,
                    sampleTiming: &timing, sampleBufferOut: &sample
                )
                guard videoInput.append(try XCTUnwrap(sample)) else { throw writer.error ?? FixtureError("video append failed") }
                nextFrame += 1
                if nextFrame == frameCount { videoInput.markAsFinished() }
                progressed = true
            }
            if nextChunk < chunks.count, audioInput.isReadyForMoreMediaData {
                let (start, samples) = chunks[nextChunk]
                let time = CMTime(seconds: audioStart, preferredTimescale: CMTimeScale(rate)) + CMTime(value: CMTimeValue(start), timescale: CMTimeScale(rate))
                let buffer = try audioSampleBuffer(samples, format: audioFormat, at: time)
                guard audioInput.append(buffer) else { throw writer.error ?? FixtureError("audio append failed") }
                nextChunk += 1
                // Say so the moment a track runs out: until then the writer holds the other track
                // back, waiting for more of this one to interleave with it, and both stall.
                if nextChunk == chunks.count { audioInput.markAsFinished() }
                progressed = true
            }
            if writer.status == .failed { throw writer.error ?? FixtureError("writer failed") }
            if progressed {
                lastProgress = Date()
            } else {
                guard Date().timeIntervalSince(lastProgress) < 5 else {
                    throw FixtureError("writer stuck at video \(nextFrame)/\(frameCount), audio \(nextChunk)/\(chunks.count)")
                }
                try await Task.sleep(nanoseconds: 1_000_000)
            }
        }
        await withCheckedContinuation { continuation in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else { throw writer.error ?? FixtureError("writer didn’t finish") }
    }

    private static func audioSampleBuffer(_ samples: [Float], format: CMAudioFormatDescription, at time: CMTime) throws -> CMSampleBuffer {
        let length = samples.count * MemoryLayout<Float>.size
        var block: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil,
            customBlockSource: nil, offsetToData: 0, dataLength: length,
            flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
        )
        let data = try XCTUnwrap(status == kCMBlockBufferNoErr ? block : nil)
        status = samples.withUnsafeBytes { bytes in
            CMBlockBufferReplaceDataBytes(with: bytes.baseAddress!, blockBuffer: data, offsetIntoDestination: 0, dataLength: length)
        }
        XCTAssertEqual(status, kCMBlockBufferNoErr)
        var buffer: CMSampleBuffer?
        status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: data, formatDescription: format,
            sampleCount: samples.count, presentationTimeStamp: time,
            packetDescriptions: nil, sampleBufferOut: &buffer
        )
        return try XCTUnwrap(status == noErr ? buffer : nil)
    }
}

private struct FixtureError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
