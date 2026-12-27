import AVFAudio
import Foundation

struct TrackMetadata: Equatable, Sendable {
    var title: String
    var artist: String
    var bpm: Double?

    init(title: String, artist: String, bpm: Double? = nil) {
        self.title = title
        self.artist = artist
        self.bpm = bpm
    }
}

struct LoadedTrack: Sendable {
    let buffer: TrackBuffer
    let bins: [WaveformBin]
    let metadata: TrackMetadata
    var durationSeconds: Double { buffer.durationSeconds }
}

enum TrackLoadError: Error, LocalizedError {
    case decodeFailed, emptyFile
    var errorDescription: String? {
        switch self {
        case .decodeFailed: "Couldn't decode this file. Unsupported or corrupt audio."
        case .emptyFile: "This file contains no audio."
        }
    }
}

/// Best-effort BPM from a `name_128`-style filename suffix (how the bundled
/// demo loops encode their tempo). Rejects values outside a sane DJ range.
func bpm(fromTrackName name: String) -> Double? {
    guard let match = name.range(of: #"_(\d{2,3})$"#, options: .regularExpression),
          let value = Double(name[match].dropFirst()), (40...220).contains(value)
    else { return nil }
    return value
}

enum TrackLoader {
    /// Decode any AVAudioFile-readable file, resample to the engine format, and compute waveform bins.
    static func load(url: URL, binsPerSecond: Double) async throws -> LoadedTrack {
        try await Task.detached(priority: .userInitiated) {
            let file = try AVAudioFile(forReading: url)
            let srcFormat = file.processingFormat
            let dstFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                          sampleRate: EngineFormat.sampleRate,
                                          channels: AVAudioChannelCount(EngineFormat.channelCount),
                                          interleaved: false)!
            guard let converter = AVAudioConverter(from: srcFormat, to: dstFormat) else {
                throw TrackLoadError.decodeFailed
            }

            // Read whole source file into a buffer.
            let srcCapacity = AVAudioFrameCount(file.length)
            guard srcCapacity > 0,
                  let srcBuffer = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: srcCapacity) else {
                throw TrackLoadError.emptyFile
            }
            try file.read(into: srcBuffer)

            // Convert (handles sample-rate + channel changes).
            let ratio = EngineFormat.sampleRate / srcFormat.sampleRate
            let dstCapacity = AVAudioFrameCount(Double(srcBuffer.frameLength) * ratio) + 1024
            guard let dstBuffer = AVAudioPCMBuffer(pcmFormat: dstFormat, frameCapacity: dstCapacity) else {
                throw TrackLoadError.decodeFailed
            }
            var fed = false
            var convError: NSError?
            converter.convert(to: dstBuffer, error: &convError) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true; status.pointee = .haveData; return srcBuffer
            }
            if let convError { throw convError }

            let frames = Int(dstBuffer.frameLength)
            guard frames > 0 else { throw TrackLoadError.emptyFile }

            // Copy into our TrackBuffer.
            let track = TrackBuffer(channelCount: EngineFormat.channelCount,
                                    frameCount: frames, sampleRate: EngineFormat.sampleRate)
            let chData = dstBuffer.floatChannelData!
            for c in 0..<EngineFormat.channelCount {
                let src = chData[min(c, Int(dstBuffer.format.channelCount) - 1)]
                track.copyChannel(c, from: Array(UnsafeBufferPointer(start: src, count: frames)))
            }

            // Bins from mono mix.
            let mono = track.monoMix()
            let fpb = framesPerBin(binsPerSecond: binsPerSecond, sampleRate: EngineFormat.sampleRate)
            var bins = mono.withUnsafeBufferPointer {
                computeWaveformBins($0.baseAddress!, frameCount: frames, framesPerBin: fpb)
            }
            let bands = mono.withUnsafeBufferPointer {
                dominantBands($0.baseAddress!, frameCount: frames, framesPerBin: fpb,
                              sampleRate: EngineFormat.sampleRate)
            }
            for i in bins.indices { bins[i].band = bands[i] }

            let name = url.deletingPathExtension().lastPathComponent
            return LoadedTrack(buffer: track, bins: bins,
                               metadata: TrackMetadata(title: name, artist: "Unknown",
                                                       bpm: bpm(fromTrackName: name)))
        }.value
    }
}
