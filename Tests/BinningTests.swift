import XCTest
@testable import DJApp

final class BinningTests: XCTestCase {
    func testBinCountAndExtremes() {
        // 8 frames, 2 frames per bin -> 4 bins.
        let mono: [Float] = [0.1, -0.2, 0.5, -0.6, 0.0, 0.0, 0.9, -0.1]
        let bins = mono.withUnsafeBufferPointer {
            computeWaveformBins($0.baseAddress!, frameCount: 8, framesPerBin: 2)
        }
        XCTAssertEqual(bins.count, 4)
        XCTAssertEqual(bins[0], WaveformBin(min: -0.2, max: 0.1))
        XCTAssertEqual(bins[1], WaveformBin(min: -0.6, max: 0.5))
        XCTAssertEqual(bins[2], WaveformBin(min: 0.0, max: 0.0))
        XCTAssertEqual(bins[3], WaveformBin(min: -0.1, max: 0.9))
    }

    func testBandsFollowTheSound() {
        // One second each of bass, voice-range and cymbal-range tone.
        let samples = [60.0, 900, 9_000].flatMap { hz in
            (0..<44_100).map { Float(0.5 * sin(2 * .pi * hz * Double($0) / 44_100)) }
        }
        let bands = samples.withUnsafeBufferPointer {
            dominantBands($0.baseAddress!, frameCount: samples.count, framesPerBin: 441, sampleRate: 44_100)
        }
        XCTAssertEqual(bands.count, 300)
        XCTAssertEqual([bands[50], bands[150], bands[250]], [.low, .mid, .high])
    }

    func testOverviewKeepsPeaksAndShortTracks() {
        var bins = [WaveformBin](repeating: WaveformBin(min: -0.1, max: 0.1, band: .high), count: 1_000)
        bins[555] = WaveformBin(min: -0.9, max: 0.8, band: .low)
        let overview = overviewBins(bins, columns: 100)
        XCTAssertEqual(overview.count, 100)
        XCTAssertEqual(overview[55], WaveformBin(min: -0.9, max: 0.8, band: .high))
        XCTAssertEqual(overviewBins(Array(bins.prefix(10)), columns: 100).count, 10)
    }

    func testRaggedTailBin() {
        let mono: [Float] = [0.3, 0.4, 0.7] // 3 frames, 2 per bin -> 2 bins (last ragged)
        let bins = mono.withUnsafeBufferPointer {
            computeWaveformBins($0.baseAddress!, frameCount: 3, framesPerBin: 2)
        }
        XCTAssertEqual(bins.count, 2)
        XCTAssertEqual(bins[1], WaveformBin(min: 0.7, max: 0.7))
    }
}
