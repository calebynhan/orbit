import Accelerate

/// Lines up two recordings of the same sound (your voice, heard by the same mic in the screen
/// file and in the camera file) so the face cam's lips match the voice exactly.
public enum AudioAlignment {
    public struct Match: Equatable, Sendable {
        /// Seconds on the reference timeline at which probe time 0 occurs.
        public let offset: Double
        /// Normalized correlation at the match, 0...1. Same mic, same voice is typically > 0.5.
        public let confidence: Double

        public init(offset: Double, confidence: Double) {
            self.offset = offset
            self.confidence = confidence
        }
    }

    /// Finds `offset` such that `probe[t]` sounds like `reference[t + offset]`.
    ///
    /// - Parameters:
    ///   - reference: mono samples; index 0 is reference time 0 (the screen recording).
    ///   - probe: mono samples; index 0 is probe time 0 (the camera recording).
    ///   - sampleRate: shared by both arrays.
    ///   - expectedOffset: rough guess (from start callbacks); the search is centered on it.
    ///   - searchRadius: how far either side of the guess to look, in seconds.
    ///   - window: length of the probe excerpt that is matched, in seconds. The loudest stretch is used.
    ///   - minimumConfidence: below this, the match is rejected as unreliable.
    /// - Returns: `nil` when there's too little sound, too little overlap, or no confident match.
    public static func align(
        reference: [Float],
        probe: [Float],
        sampleRate: Double,
        expectedOffset: Double,
        searchRadius: Double,
        window: Double,
        minimumConfidence: Double = 0.3
    ) -> Match? {
        guard sampleRate > 0, searchRadius >= 0, window > 0 else { return nil }
        let expected = Int((expectedOffset * sampleRate).rounded())
        let radius = Int((searchRadius * sampleRate).rounded())
        let lagMin = expected - radius
        let lagCount = 2 * radius + 1

        // Probe samples that land inside the reference at the expected offset.
        let overlapStart = max(0, -expected)
        let overlapEnd = min(probe.count, reference.count - expected)
        let length = min(Int(window * sampleRate), overlapEnd - overlapStart)
        guard length >= Int(sampleRate * 0.5) else { return nil }

        let probeEnergy = prefixSumOfSquares(probe)
        let start = loudestStart(energy: probeEnergy, from: overlapStart, through: overlapEnd - length, length: length, hop: max(1, Int(sampleRate / 10)))
        let excerpt = Array(probe[start..<(start + length)])
        let excerptEnergy = probeEnergy[start + length] - probeEnergy[start]
        guard excerptEnergy / Double(length) > 1e-8 else { return nil } // silence

        // Reference stretch covering every candidate lag, zero-padded past either end.
        let segmentStart = start + lagMin
        let segmentLength = lagCount + length - 1
        var segment = [Float](repeating: 0, count: segmentLength)
        let copyFrom = max(segmentStart, 0)
        let copyTo = min(segmentStart + segmentLength, reference.count)
        if copyTo > copyFrom {
            segment.replaceSubrange((copyFrom - segmentStart)..<(copyTo - segmentStart), with: reference[copyFrom..<copyTo])
        }

        // scores[i] = Σ segment[i + p] · excerpt[p]  (vDSP_conv correlates with a positive filter stride)
        var scores = [Float](repeating: 0, count: lagCount)
        segment.withUnsafeBufferPointer { a in
            excerpt.withUnsafeBufferPointer { f in
                scores.withUnsafeMutableBufferPointer { c in
                    vDSP_conv(a.baseAddress!, 1, f.baseAddress!, 1, c.baseAddress!, 1, vDSP_Length(lagCount), vDSP_Length(length))
                }
            }
        }

        let segmentEnergy = prefixSumOfSquares(segment)
        var best = (index: -1, score: -Double.infinity)
        for i in 0..<lagCount {
            let energy = segmentEnergy[i + length] - segmentEnergy[i]
            guard energy > 0 else { continue }
            let score = Double(scores[i]) / (excerptEnergy * energy).squareRoot()
            if score > best.score { best = (i, score) }
        }
        guard best.index >= 0, best.score >= minimumConfidence else { return nil }
        return Match(offset: Double(lagMin + best.index) / sampleRate, confidence: min(best.score, 1))
    }

    /// `result[i]` = Σ samples[0..<i]², in Double so long stretches don't lose precision.
    static func prefixSumOfSquares(_ samples: [Float]) -> [Double] {
        var sums = [Double](repeating: 0, count: samples.count + 1)
        var total = 0.0
        for (i, sample) in samples.enumerated() {
            total += Double(sample) * Double(sample)
            sums[i + 1] = total
        }
        return sums
    }

    /// Start index in `from...through` whose `length`-sample window holds the most energy.
    static func loudestStart(energy: [Double], from: Int, through: Int, length: Int, hop: Int) -> Int {
        guard through > from else { return from }
        var best = (start: from, energy: -1.0)
        for start in stride(from: from, through: through, by: hop) {
            let e = energy[start + length] - energy[start]
            if e > best.energy { best = (start, e) }
        }
        return best.start
    }
}
