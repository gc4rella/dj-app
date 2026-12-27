import Foundation

enum DeckSide: Sendable {
    case a, b

    var other: DeckSide { self == .a ? .b : .a }
    var name: String { self == .a ? "deck A" : "deck B" }
}

/// What one deck was doing at one moment, with everything needed to put it back.
struct DeckSample: Equatable, Sendable {
    /// Identifies the loaded track; changes with every load.
    var loadID = 0
    var isPlaying = false
    var position: Double = 0
    var tempoPercent: Double = 0
    var volume: Double = 1
    var eqLow: Double = 0
    var eqMid: Double = 0
    var eqHigh: Double = 0
    var filter: Double = 0
    var isLooping = false
    var beatLoop: Range<Double>?
    /// Volume fader and crossfader combined, linear.
    var gain: Double = 1
    /// Post-EQ level before `gain`, linear RMS.
    var rms: Double = 0

    /// Quieter than this (about -24 dB) a deck no longer counts as part of the mix.
    static let audibleGain = 0.06
    /// Below this the bass is considered out of the way (LOW down, or fader low).
    static let bassUpDecibels = -10.0
    /// A high-pass above this has taken the kick and bassline out.
    static let bassFilterHz = 150.0

    var isAudible: Bool { isPlaying && gain > Self.audibleGain }

    /// The controls let this deck's low end through. Says nothing about whether
    /// the track has any bass at this point; see `BassMap`.
    var isBassUp: Bool {
        guard isAudible else { return false }
        if let hz = FilterSetting(position: filter).highPassHz, hz >= Self.bassFilterHz { return false }
        return 20 * log10(gain) + eqLow > Self.bassUpDecibels
    }

    /// Power this deck adds to the main output.
    var outputPower: Double { isPlaying ? gain * gain * rms * rms : 0 }
}

/// Both decks and the crossfader at one moment.
struct MixSample: Equatable, Sendable {
    var time: Double
    var crossfader: Double = 0.5
    var a = DeckSample()
    var b = DeckSample()

    enum Audible: Equatable { case none, only(DeckSide), both }

    subscript(side: DeckSide) -> DeckSample {
        get { side == .a ? a : b }
        set { if side == .a { a = newValue } else { b = newValue } }
    }

    var audible: Audible {
        switch (a.isAudible, b.isAudible) {
        case (true, true): .both
        case (true, false): .only(.a)
        case (false, true): .only(.b)
        case (false, false): .none
        }
    }

    var outputPower: Double { a.outputPower + b.outputPower }
}
