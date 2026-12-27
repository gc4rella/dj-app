import AVFAudio
import Foundation
#if os(iOS)
import os
#endif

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
    case decodeFailed, emptyFile, notEnoughMemory
    var errorDescription: String? {
        switch self {
        case .decodeFailed: "Couldn't decode this file. Unsupported or corrupt audio."
        case .emptyFile: "This file contains no audio."
        case .notEnoughMemory: "Not enough memory for a track this long."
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
    /// Frames decoded at a time. Small next to a track, so decoding needs little more
    /// memory than the finished track itself.
    private static let chunkFrames: AVAudioFrameCount = 65_536

    /// Decode any AVAudioFile-readable file, resample to the engine format, and compute waveform bins.
    /// Stops early when the calling task is cancelled, because another track was picked.
    static func load(url: URL, binsPerSecond: Double) async throws -> LoadedTrack {
        let work = Task.detached(priority: .userInitiated) {
            let track = try decode(url: url)
            let name = url.deletingPathExtension().lastPathComponent
            return LoadedTrack(buffer: track, bins: try waveform(of: track, binsPerSecond: binsPerSecond),
                               metadata: TrackMetadata(title: name, artist: "Unknown",
                                                       bpm: bpm(fromTrackName: name)))
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    private static func decode(url: URL) throws -> TrackBuffer {
        let file = try AVAudioFile(forReading: url)
        let srcFormat = file.processingFormat
        let dstFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                      sampleRate: EngineFormat.sampleRate,
                                      channels: AVAudioChannelCount(EngineFormat.channelCount),
                                      interleaved: false)!
        guard file.length > 0 else { throw TrackLoadError.emptyFile }
        // The converter handles sample-rate and channel changes.
        guard let converter = AVAudioConverter(from: srcFormat, to: dstFormat),
              let source = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: chunkFrames),
              let converted = AVAudioPCMBuffer(pcmFormat: dstFormat, frameCapacity: chunkFrames) else {
            throw TrackLoadError.decodeFailed
        }

        let ratio = EngineFormat.sampleRate / srcFormat.sampleRate
        let capacity = Int(Double(file.length) * ratio) + 1024
        guard hasMemory(forFrames: capacity) else { throw TrackLoadError.notEnoughMemory }
        let track = TrackBuffer(channelCount: EngineFormat.channelCount,
                                frameCount: capacity, sampleRate: EngineFormat.sampleRate)

        var readError: Error?
        var finished = false
        while !finished {
            try Task.checkCancellation()
            var conversionError: NSError?
            let status = converter.convert(to: converted, error: &conversionError) { _, inputStatus in
                do {
                    if file.framePosition < file.length {
                        try file.read(into: source)
                        if source.frameLength > 0 {
                            inputStatus.pointee = .haveData
                            return source
                        }
                    }
                } catch {
                    readError = error
                }
                inputStatus.pointee = .endOfStream
                return nil
            }
            if let error = readError ?? conversionError { throw error }
            guard status != .error, let channels = converted.floatChannelData else {
                throw TrackLoadError.decodeFailed
            }
            track.append(channels, frames: Int(converted.frameLength))
            finished = status == .endOfStream || converted.frameLength == 0
        }
        track.finishAppending()
        guard track.frameCount > 0 else { throw TrackLoadError.emptyFile }
        return track
    }

    private static func waveform(of track: TrackBuffer, binsPerSecond: Double) throws -> [WaveformBin] {
        let fpb = framesPerBin(binsPerSecond: binsPerSecond, sampleRate: track.sampleRate)
        var bins: [WaveformBin] = []
        var analyzer = BandAnalyzer(framesPerBin: fpb, sampleRate: track.sampleRate)
        for start in stride(from: 0, to: track.frameCount, by: fpb * 256) {
            try Task.checkCancellation()
            let mono = track.monoMix(start..<min(start + fpb * 256, track.frameCount))
            mono.withUnsafeBufferPointer {
                bins += computeWaveformBins($0.baseAddress!, frameCount: $0.count, framesPerBin: fpb)
                analyzer.add($0)
            }
        }
        for (i, band) in analyzer.dominantBands().enumerated() { bins[i].band = band }
        return bins
    }

    /// iOS closes an app that uses too much memory, which would stop both decks.
    /// Refusing the track beforehand keeps the music playing.
    private static func hasMemory(forFrames frames: Int) -> Bool {
        #if os(iOS)
        let available = os_proc_available_memory()
        let needed = frames * EngineFormat.channelCount * MemoryLayout<Float>.size
        return available == 0 || needed + 100_000_000 < available   // 0: the system can't tell
        #else
        return true
        #endif
    }
}
