import XCTest
import AVFAudio
@testable import DJApp

final class DemoLoopGeneratorTests: XCTestCase {
    func testWritesReadableWav() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("demo_\(UUID().uuidString).wav")
        try DemoLoopGenerator.writeFourOnFloor(to: url, bpm: 124, bars: 2)
        let file = try AVAudioFile(forReading: url)
        XCTAssertGreaterThan(file.length, 0)
        XCTAssertEqual(file.fileFormat.sampleRate, 44100, accuracy: 1)
        try? FileManager.default.removeItem(at: url)
    }
}
