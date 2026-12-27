# DJApp

DJApp is a native SwiftUI two-deck DJ mixer for iPhone, iPad, and macOS. It has a custom real-time audio engine, bundled club loops, local track importing, beat detection and sync, waveform seeking, looping, cue controls, and audible platter scratching.

## Features

- Two independent decks with play/pause, cue, tempo, volume, three-band EQ, and a one-knob low-pass/high-pass filter
- Beat loops from 1/4 to 32 beats, snapped to the detected beat grid, plus whole-track repeat
- Per-deck level meters
- Equal-power crossfader and per-deck gain
- Waveforms colored by bass, mids and highs, with a full-track overview, playhead, cue point, and detected beat-grid markers
- BPM detection and tempo/phase sync
- Forward and reverse audible scratching from the platter
- Four procedurally generated, royalty-free demo loops loaded on first launch
- Mixing coach: after each transition, one card with what went well, one thing to fix, and a button to try again
- Local audio import with persisted library entries
- Search and download of openly licensed releases from the Internet Archive, straight onto a deck
- Adaptive layouts for compact and wide screens; turn a phone sideways for both decks and the mixer on one screen
- Separate YouTube video and playlist player for listening and discovery

The YouTube player is intentionally separate from the mixer. YouTube audio is not decoded into the decks, so it cannot be scratched, tempo-adjusted, EQed, or crossfaded with local tracks.

### Online sources

**Find tracks online** in the library searches the Internet Archive's netlabel collection, which needs no account or API key. Only Creative Commons and public-domain releases whose licence permits adaptations are shown. Releases marked non-commercial are labelled, and can be hidden when picking music for a paid gig. Downloaded tracks keep their artist, licence and source link. Tracks over 15 minutes can't be loaded, because a deck holds the whole decoded track in memory.

New sources conform to `OnlineCatalog`. It is only for services whose terms allow their audio to be downloaded and mixed.

## Requirements

- Xcode 16 or later
- iOS 18 or later, or macOS 15 or later
- Swift 6

DJApp uses Apple frameworks only and has no third-party package dependencies.

## Getting started

1. Open `DJApp.xcodeproj` in Xcode.
2. Select the `DJApp` scheme and an iPhone, iPad, or Mac destination.
3. Build and run.

The first two bundled loops are loaded into decks A and B automatically. Open the library from either deck to choose another bundled loop or import a local audio file.

## Testing

Run the complete macOS test suite from the command line:

```sh
xcodebuild \
  -project DJApp.xcodeproj \
  -scheme DJApp \
  -destination 'platform=macOS' \
  test
```

The tests cover audio-buffer handling, DSP helpers, crossfading, waveform binning, track loading, demo-loop generation, beat-grid analysis, sync behavior, scratching, YouTube URL parsing, licence handling, online catalogue parsing, and library storage.

## Demo loops

The bundled WAV files are generated deterministically by `DemoLoopGenerator`. To regenerate them from the repository root:

```sh
swiftc \
  Sources/Audio/TrackBuffer.swift \
  Sources/Audio/DemoLoopGenerator.swift \
  Tools/GenerateDemoLoops.swift \
  -o /tmp/generate-dj-loops
/tmp/generate-dj-loops
```

Generated files are written to `Sources/Resources/DemoLoops`.

## Project structure

```text
Sources/
  App/        App lifecycle and root composition
  Audio/      Audio graph, decks, DSP, loading, beat analysis, demo generation
  State/      Observable view models and track-library models
  Coach/      Transition recording, scoring, and the feedback card
  Online/     Openly licensed catalogue search, licences, and downloads
  Streaming/  YouTube media parsing and embedded player bridge
  UI/         SwiftUI mixer controls, decks, waveforms, and streaming screen
  Resources/  Asset catalog and bundled demo loops
Tests/        Unit and integration tests
Tools/        Demo-loop generation utility
docs/         Design notes and implementation plans
```

## Architecture

DJApp separates the UI, state, and audio layers. SwiftUI views send user intent through observable view models; the view models update deck and mixer state; and the audio layer renders decoded PCM through `AVAudioEngine`. Playback-critical state is communicated to the render path without performing file I/O or allocations inside the audio callback.

## License

DJApp is available under the [MIT License](LICENSE).
