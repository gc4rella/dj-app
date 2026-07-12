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

    func testWritesEveryClubStyleAsStereoWav() throws {
        for style in DemoLoopGenerator.ClubStyle.allCases {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(style.fileName)_\(UUID().uuidString).wav")
            defer { try? FileManager.default.removeItem(at: url) }

            try DemoLoopGenerator.writeClubLoop(to: url, style: style, bars: 1)
            let file = try AVAudioFile(forReading: url)

            XCTAssertGreaterThan(file.length, 0)
            XCTAssertEqual(file.fileFormat.channelCount, 2)
            XCTAssertEqual(file.fileFormat.sampleRate, 44_100, accuracy: 1)
        }
    }
}
