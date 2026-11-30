import XCTest
@testable import OrbitCore

final class AudioAlignmentTests: XCTestCase {
    private let rate = 1000.0

    /// Deterministic noise in -1...1 (a stand-in for speech).
    private func noise(count: Int, seed: UInt64) -> [Float] {
        var state = seed
        return (0..<count).map { _ in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Float(Int64(bitPattern: state >> 1) % 2001) / 1000 - 1
        }
    }

    /// The camera hears the same sound, starting `lag` samples into the screen recording.
    private func camera(hearing reference: [Float], from lag: Int, count: Int, hiss: Float = 0) -> [Float] {
        let extra = noise(count: count, seed: 99)
        return (0..<count).map { i in
            let j = i + lag
            let voice = j >= 0 && j < reference.count ? reference[j] : 0
            return voice + hiss * extra[i]
        }
    }

    func testFindsCameraStartingAfterScreen() throws {
        let screen = noise(count: 10_000, seed: 1)
        let cam = camera(hearing: screen, from: 1_234, count: 6_000)
        // The callbacks guessed 1.0 s; the truth is 1.234 s.
        let match = try XCTUnwrap(AudioAlignment.align(reference: screen, probe: cam, sampleRate: rate, expectedOffset: 1.0, searchRadius: 0.5, window: 2))
        XCTAssertEqual(match.offset, 1.234, accuracy: 0.5 / rate)
        XCTAssertGreaterThan(match.confidence, 0.95)
    }

    func testFindsCameraStartingBeforeScreen() throws {
        let screen = noise(count: 8_000, seed: 2)
        let cam = camera(hearing: screen, from: -300, count: 8_000)
        let match = try XCTUnwrap(AudioAlignment.align(reference: screen, probe: cam, sampleRate: rate, expectedOffset: -0.1, searchRadius: 0.5, window: 2))
        XCTAssertEqual(match.offset, -0.3, accuracy: 0.5 / rate)
    }

    func testToleratesBackgroundHiss() throws {
        let screen = noise(count: 10_000, seed: 3)
        let cam = camera(hearing: screen, from: 2_050, count: 6_000, hiss: 0.5)
        let match = try XCTUnwrap(AudioAlignment.align(reference: screen, probe: cam, sampleRate: rate, expectedOffset: 2.2, searchRadius: 0.4, window: 3))
        XCTAssertEqual(match.offset, 2.05, accuracy: 0.5 / rate)
    }

    func testUnrelatedSoundIsRejected() {
        let screen = noise(count: 10_000, seed: 4)
        let cam = noise(count: 6_000, seed: 5)
        XCTAssertNil(AudioAlignment.align(reference: screen, probe: cam, sampleRate: rate, expectedOffset: 1, searchRadius: 0.5, window: 2))
    }

    func testSilenceIsRejected() {
        let screen = noise(count: 10_000, seed: 6)
        let cam = [Float](repeating: 0, count: 6_000)
        XCTAssertNil(AudioAlignment.align(reference: screen, probe: cam, sampleRate: rate, expectedOffset: 1, searchRadius: 0.5, window: 2))
    }

    func testTooLittleOverlapIsRejected() {
        let screen = noise(count: 1_000, seed: 7)
        let cam = camera(hearing: screen, from: 900, count: 1_000)
        XCTAssertNil(AudioAlignment.align(reference: screen, probe: cam, sampleRate: rate, expectedOffset: 0.9, searchRadius: 0.1, window: 2))
    }

    func testUsesTheLoudestStretch() throws {
        // Quiet for the first 3 s, then talking. The match should still lock on.
        var screen = noise(count: 12_000, seed: 8)
        for i in 0..<4_000 { screen[i] *= 0.001 }
        let cam = camera(hearing: screen, from: 700, count: 9_000)
        let match = try XCTUnwrap(AudioAlignment.align(reference: screen, probe: cam, sampleRate: rate, expectedOffset: 0.6, searchRadius: 0.3, window: 2))
        XCTAssertEqual(match.offset, 0.7, accuracy: 0.5 / rate)
    }
}
