# djay Clone — Milestone 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A working SwiftUI DJ app that mixes two real audio tracks with crossfader, per-deck volume, tempo, 3-band EQ, and a scrolling waveform.

**Architecture:** Three layers — Audio (AVAudioEngine + custom `AVAudioSourceNode` per deck, real-time-safe via atomics and raw sample pointers), State (`@MainActor ObservableObject` view models), UI (SwiftUI, size-class adaptive). The audio render thread reads lock-free atomics; the UI reads playback position via a `CADisplayLink`.

**Tech Stack:** Swift 6, SwiftUI, AVFAudio, Accelerate (vDSP), `Synchronization` (`Atomic`). iOS 18+ / macOS 15+ (Mac Catalyst). No third-party dependencies.

**Reference spec:** `docs/superpowers/specs/2026-06-30-djay-clone-design.md`

---

## Conventions

- Bundle id: `com.dj-app.DJApp`. App target name: `DJApp`. Test target: `DJAppTests`.
- Deployment target: iOS 18.0 / macOS 15.0. Reason: Swift stdlib `Synchronization.Atomic` requires iOS 18 / macOS 15. This avoids a C atomics shim.
- Engine processing format everywhere: **Float32, deinterleaved, 2 channels, 44100 Hz**. Constant `EngineFormat.sampleRate = 44100`.
- Run unit tests on the macOS host (fast): `xcodebuild test -scheme DJApp -destination 'platform=macOS'`. Audio output verified manually on the iOS Simulator / device.
- Commit after every task (each task ends in a commit step).

## File Structure

```
DJApp.xcodeproj/project.pbxproj      # hand-rolled, synchronized folder groups
Sources/
  App/
    DJApp.swift                      # @main entry
    DJView.swift                     # adaptive root
    AppModel.swift                   # owns AudioGraph + view models, wires CADisplayLink
  Audio/
    EngineFormat.swift               # format constants
    Atomics.swift                    # AtomicDouble helper over Atomic<UInt64>
    DSP.swift                        # interpolation, crossfade, tempo, binning (pure)
    WaveformBin.swift                # value type
    TrackBuffer.swift                # raw float storage, interpolated read
    TrackLoader.swift                # decode + convert + bins
    Deck.swift                       # source node + EQ + gain, RT context
    AudioGraph.swift                 # engine, session, two decks
    DemoLoopGenerator.swift          # synthesize WAV demo loops (dev tool + runtime fallback)
  State/
    TrackRef.swift                   # identifies a loadable track
    TrackSource.swift               # protocol + LocalTrackSource
    DeckViewModel.swift
    MixerViewModel.swift
    LibraryViewModel.swift
  UI/
    KnobView.swift
    FaderView.swift
    CrossfaderView.swift
    TransportControls.swift
    PlatterView.swift
    WaveformView.swift
    DeckView.swift
    LibraryView.swift
  Resources/
    Assets.xcassets/                 # app icon, accent
    DemoLoops/                       # generated .wav files committed here
Tests/
  DSPTests.swift
  CrossfadeTests.swift
  BinningTests.swift
  TrackBufferTests.swift
  TrackLoaderTests.swift
  DemoLoopGeneratorTests.swift
```

Sources/ and Tests/ are each a single **synchronized root group** — new Swift files are picked up automatically; no pbxproj edits when adding files.

---

## Task 0: Project scaffold that builds an empty app

**Files:**
- Create: `DJApp.xcodeproj/project.pbxproj`
- Create: `Sources/App/DJApp.swift`
- Create: `Sources/App/DJView.swift`
- Create: `Sources/Resources/Assets.xcassets/Contents.json`
- Create: `Sources/Resources/Assets.xcassets/AccentColor.colorset/Contents.json`
- Create: `Tests/SmokeTests.swift`

- [ ] **Step 1: Write `project.pbxproj`**

Create `DJApp.xcodeproj/project.pbxproj` with two synchronized groups (Sources, Tests), an iOS+macOS app target and a unit-test target. Use this exact file:

```
// !$*UTF8*$!
{
	archiveVersion = 1;
	objectVersion = 77;
	rootObject = AA0000000000000000000001;
	objects = {

		AA0000000000000000000001 /* Project */ = {
			isa = PBXProject;
			attributes = { LastSwiftUpdateCheck = 1640; BuildIndependentTargetsInParallel = 1; };
			buildConfigurationList = AA0000000000000000000002;
			compatibilityVersion = "Xcode 15.0";
			mainGroup = AA0000000000000000000010;
			productRefGroup = AA0000000000000000000011;
			projectDirPath = "";
			projectRoot = "";
			targets = ( AA0000000000000000000020, AA0000000000000000000021 );
		};

		AA0000000000000000000010 /* MainGroup */ = {
			isa = PBXGroup;
			children = ( AA0000000000000000000030, AA0000000000000000000031, AA0000000000000000000011 );
			sourceTree = "<group>";
		};
		AA0000000000000000000011 /* Products */ = {
			isa = PBXGroup;
			children = ( AA0000000000000000000040, AA0000000000000000000041 );
			name = Products;
			sourceTree = "<group>";
		};
		AA0000000000000000000030 /* Sources */ = {
			isa = PBXFileSystemSynchronizedRootGroup;
			path = Sources;
			sourceTree = "<group>";
		};
		AA0000000000000000000031 /* Tests */ = {
			isa = PBXFileSystemSynchronizedRootGroup;
			path = Tests;
			sourceTree = "<group>";
		};

		AA0000000000000000000040 /* DJApp.app */ = {
			isa = PBXFileReference; explicitFileType = wrapper.application;
			includeInIndex = 0; path = DJApp.app; sourceTree = BUILT_PRODUCTS_DIR;
		};
		AA0000000000000000000041 /* DJAppTests.xctest */ = {
			isa = PBXFileReference; explicitFileType = wrapper.cfbundle;
			includeInIndex = 0; path = DJAppTests.xctest; sourceTree = BUILT_PRODUCTS_DIR;
		};

		AA0000000000000000000020 /* DJApp target */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = AA0000000000000000000050;
			buildPhases = ( AA0000000000000000000060 );
			fileSystemSynchronizedGroups = ( AA0000000000000000000030 );
			name = DJApp; productName = DJApp;
			productReference = AA0000000000000000000040; productType = "com.apple.product-type.application";
		};
		AA0000000000000000000021 /* DJAppTests target */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = AA0000000000000000000051;
			buildPhases = ( AA0000000000000000000061 );
			dependencies = ( AA0000000000000000000070 );
			fileSystemSynchronizedGroups = ( AA0000000000000000000031 );
			name = DJAppTests; productName = DJAppTests;
			productReference = AA0000000000000000000041; productType = "com.apple.product-type.bundle.unit-test";
		};

		AA0000000000000000000060 /* Sources phase app */ = { isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; };
		AA0000000000000000000061 /* Sources phase tests */ = { isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; };

		AA0000000000000000000070 /* test->app dependency */ = {
			isa = PBXTargetDependency; target = AA0000000000000000000020; targetProxy = AA0000000000000000000071;
		};
		AA0000000000000000000071 = {
			isa = PBXContainerItemProxy; containerPortal = AA0000000000000000000001;
			proxyType = 1; remoteGlobalIDString = AA0000000000000000000020; remoteInfo = DJApp;
		};

		AA0000000000000000000002 /* project config list */ = {
			isa = XCConfigurationList; defaultConfigurationName = Release;
			buildConfigurations = ( AA0000000000000000000080, AA0000000000000000000081 );
		};
		AA0000000000000000000050 /* app config list */ = {
			isa = XCConfigurationList; defaultConfigurationName = Release;
			buildConfigurations = ( AA0000000000000000000082, AA0000000000000000000083 );
		};
		AA0000000000000000000051 /* tests config list */ = {
			isa = XCConfigurationList; defaultConfigurationName = Release;
			buildConfigurations = ( AA0000000000000000000084, AA0000000000000000000085 );
		};

		AA0000000000000000000080 /* project Debug */ = { isa = XCBuildConfiguration; name = Debug; buildSettings = {
			SWIFT_VERSION = 6.0; IPHONEOS_DEPLOYMENT_TARGET = 18.0; MACOSX_DEPLOYMENT_TARGET = 15.0;
			SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx";
			SUPPORTS_MACCATALYST = YES; CLANG_ENABLE_MODULES = YES; SWIFT_OPTIMIZATION_LEVEL = "-Onone";
			ONLY_ACTIVE_ARCH = YES; ENABLE_PREVIEWS = YES;
		}; };
		AA0000000000000000000081 /* project Release */ = { isa = XCBuildConfiguration; name = Release; buildSettings = {
			SWIFT_VERSION = 6.0; IPHONEOS_DEPLOYMENT_TARGET = 18.0; MACOSX_DEPLOYMENT_TARGET = 15.0;
			SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx";
			SUPPORTS_MACCATALYST = YES; SWIFT_OPTIMIZATION_LEVEL = "-O"; ENABLE_PREVIEWS = YES;
		}; };

		AA0000000000000000000082 /* app Debug */ = { isa = XCBuildConfiguration; name = Debug; buildSettings = {
			PRODUCT_BUNDLE_IDENTIFIER = "com.dj-app.DJApp"; PRODUCT_NAME = DJApp;
			GENERATE_INFOPLIST_FILE = YES; INFOPLIST_KEY_UILaunchScreen_Generation = YES;
			INFOPLIST_KEY_NSMicrophoneUsageDescription = "Not used in this version.";
			ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon; ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
			TARGETED_DEVICE_FAMILY = "1,2"; CODE_SIGN_STYLE = Automatic; SWIFT_EMIT_LOC_STRINGS = YES;
		}; };
		AA0000000000000000000083 /* app Release */ = { isa = XCBuildConfiguration; name = Release; buildSettings = {
			PRODUCT_BUNDLE_IDENTIFIER = "com.dj-app.DJApp"; PRODUCT_NAME = DJApp;
			GENERATE_INFOPLIST_FILE = YES; INFOPLIST_KEY_UILaunchScreen_Generation = YES;
			INFOPLIST_KEY_NSMicrophoneUsageDescription = "Not used in this version.";
			ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon; ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
			TARGETED_DEVICE_FAMILY = "1,2"; CODE_SIGN_STYLE = Automatic; SWIFT_EMIT_LOC_STRINGS = YES;
		}; };

		AA0000000000000000000084 /* tests Debug */ = { isa = XCBuildConfiguration; name = Debug; buildSettings = {
			PRODUCT_BUNDLE_IDENTIFIER = "com.dj-app.DJAppTests"; PRODUCT_NAME = DJAppTests;
			GENERATE_INFOPLIST_FILE = YES; BUNDLE_LOADER = "$(TEST_HOST)";
			TEST_HOST = "$(BUILT_PRODUCTS_DIR)/DJApp.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/DJApp";
		}; };
		AA0000000000000000000085 /* tests Release */ = { isa = XCBuildConfiguration; name = Release; buildSettings = {
			PRODUCT_BUNDLE_IDENTIFIER = "com.dj-app.DJAppTests"; PRODUCT_NAME = DJAppTests;
			GENERATE_INFOPLIST_FILE = YES; BUNDLE_LOADER = "$(TEST_HOST)";
			TEST_HOST = "$(BUILT_PRODUCTS_DIR)/DJApp.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/DJApp";
		}; };
	};
}
```

Note: if `xcodebuild` rejects `BUNDLE_LOADER`/`TEST_HOST` on the macOS destination, the test target still runs host-side; keep these settings — they are correct for the app-hosted test bundle.

- [ ] **Step 2: Write the app entry and a placeholder root view**

`Sources/App/DJApp.swift`:

```swift
import SwiftUI

@main
struct DJApp: App {
    var body: some Scene {
        WindowGroup {
            DJView()
        }
    }
}
```

`Sources/App/DJView.swift`:

```swift
import SwiftUI

struct DJView: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Text("DJApp")
                .font(.largeTitle.weight(.heavy))
                .foregroundStyle(.white)
        }
    }
}

#Preview { DJView() }
```

- [ ] **Step 3: Write asset catalog stubs**

`Sources/Resources/Assets.xcassets/Contents.json`:

```json
{ "info": { "author": "xcode", "version": 1 } }
```

`Sources/Resources/Assets.xcassets/AccentColor.colorset/Contents.json`:

```json
{ "colors": [ { "idiom": "universal" } ], "info": { "author": "xcode", "version": 1 } }
```

- [ ] **Step 4: Write a smoke test**

`Tests/SmokeTests.swift`:

```swift
import XCTest

final class SmokeTests: XCTestCase {
    func testTrue() {
        XCTAssertTrue(true)
    }
}
```

- [ ] **Step 5: Verify the app builds for iOS Simulator**

Run:
```bash
xcodebuild -project DJApp.xcodeproj -scheme DJApp \
  -destination 'generic/platform=iOS Simulator' build
```
Expected: `** BUILD SUCCEEDED **`. If the scheme is missing, create it first by opening once in Xcode or run with `-list` to confirm scheme name `DJApp`. (Xcode autogenerates a shared scheme for the single app target on first `xcodebuild`; if not, add `DJApp.xcodeproj/xcshareddata/xcschemes/DJApp.xcscheme` — open in Xcode.app once to generate.)

- [ ] **Step 6: Verify tests build/run on macOS host**

Run:
```bash
xcodebuild -project DJApp.xcodeproj -scheme DJApp -destination 'platform=macOS' test
```
Expected: `Test Suite 'SmokeTests' passed`. If macOS destination fails to resolve, use an iOS Simulator destination instead: `-destination 'platform=iOS Simulator,name=iPhone 16'`.

- [ ] **Step 7: Commit**

```bash
git add -A
git commit -m "chore: scaffold DJApp iOS/macOS project that builds empty app"
```

---

## Task 1: Engine format + atomics + interpolated sample read (DSP)

**Files:**
- Create: `Sources/Audio/EngineFormat.swift`
- Create: `Sources/Audio/Atomics.swift`
- Create: `Sources/Audio/DSP.swift`
- Test: `Tests/DSPTests.swift`

- [ ] **Step 1: Write the format + atomic helper (no test needed — trivial wrappers)**

`Sources/Audio/EngineFormat.swift`:

```swift
import Foundation

enum EngineFormat {
    static let sampleRate: Double = 44_100
    static let channelCount: Int = 2
}
```

`Sources/Audio/Atomics.swift`:

```swift
import Synchronization

/// Lock-free, allocation-free Double stored as the bit pattern of a UInt64.
/// Safe to read from the real-time audio render thread.
final class AtomicDouble: Sendable {
    private let bits: Atomic<UInt64>
    init(_ value: Double) { bits = Atomic(value.bitPattern) }
    func load() -> Double { Double(bitPattern: bits.load(ordering: .relaxed)) }
    func store(_ value: Double) { bits.store(value.bitPattern, ordering: .relaxed) }
}
```

- [ ] **Step 2: Write the failing test for interpolated read**

`Tests/DSPTests.swift`:

```swift
import XCTest
@testable import DJApp

final class DSPTests: XCTestCase {
    func testInterpolatedSampleAtIntegerIndex() {
        let samples: [Float] = [0, 1, 2, 3]
        samples.withUnsafeBufferPointer { buf in
            let v = interpolatedSample(buf.baseAddress!, frameCount: 4, at: 2.0)
            XCTAssertEqual(v, 2.0, accuracy: 1e-6)
        }
    }

    func testInterpolatedSampleMidpoint() {
        let samples: [Float] = [0, 10]
        samples.withUnsafeBufferPointer { buf in
            let v = interpolatedSample(buf.baseAddress!, frameCount: 2, at: 0.5)
            XCTAssertEqual(v, 5.0, accuracy: 1e-6)
        }
    }

    func testInterpolatedSampleClampsPastEnd() {
        let samples: [Float] = [0, 10]
        samples.withUnsafeBufferPointer { buf in
            let v = interpolatedSample(buf.baseAddress!, frameCount: 2, at: 5.0)
            XCTAssertEqual(v, 0.0, accuracy: 1e-6) // out of range -> silence
        }
    }
}
```

- [ ] **Step 3: Run the test, verify it fails**

Run: `xcodebuild -project DJApp.xcodeproj -scheme DJApp -destination 'platform=macOS' test -only-testing:DJAppTests/DSPTests`
Expected: FAIL — `interpolatedSample` not found.

- [ ] **Step 4: Implement**

`Sources/Audio/DSP.swift`:

```swift
import Foundation

/// Linear-interpolated read of a single channel buffer at a fractional frame index.
/// Returns 0 when the index is out of `[0, frameCount-1]`.
@inline(__always)
func interpolatedSample(_ ptr: UnsafePointer<Float>, frameCount: Int, at index: Double) -> Float {
    if index < 0 || index > Double(frameCount - 1) { return 0 }
    let i0 = Int(index)
    let frac = Float(index - Double(i0))
    let s0 = ptr[i0]
    let i1 = i0 + 1
    let s1 = i1 < frameCount ? ptr[i1] : s0
    return s0 + (s1 - s0) * frac
}
```

- [ ] **Step 5: Run the test, verify it passes**

Run: same command as Step 3. Expected: PASS (3 tests).

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat(audio): engine format, AtomicDouble, interpolated sample read"
```

---

## Task 2: Crossfade curve + tempo→rate mapping

**Files:**
- Modify: `Sources/Audio/DSP.swift`
- Test: `Tests/CrossfadeTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/CrossfadeTests.swift`:

```swift
import XCTest
@testable import DJApp

final class CrossfadeTests: XCTestCase {
    func testCrossfadeEnds() {
        let left = crossfadeGains(0)
        XCTAssertEqual(left.a, 1, accuracy: 1e-5)
        XCTAssertEqual(left.b, 0, accuracy: 1e-5)
        let right = crossfadeGains(1)
        XCTAssertEqual(right.a, 0, accuracy: 1e-5)
        XCTAssertEqual(right.b, 1, accuracy: 1e-5)
    }

    func testCrossfadeCenterEqualPower() {
        let mid = crossfadeGains(0.5)
        XCTAssertEqual(mid.a, Float(2).squareRoot() / 2, accuracy: 1e-5)
        XCTAssertEqual(mid.b, Float(2).squareRoot() / 2, accuracy: 1e-5)
        // equal-power: a^2 + b^2 == 1 across the range
        XCTAssertEqual(mid.a * mid.a + mid.b * mid.b, 1, accuracy: 1e-5)
    }

    func testTempoRate() {
        XCTAssertEqual(rate(forTempoPercent: 0), 1.0, accuracy: 1e-9)
        XCTAssertEqual(rate(forTempoPercent: 8), 1.08, accuracy: 1e-9)
        XCTAssertEqual(rate(forTempoPercent: -8), 0.92, accuracy: 1e-9)
    }
}
```

- [ ] **Step 2: Run, verify fail**

Run: `xcodebuild ... test -only-testing:DJAppTests/CrossfadeTests` (full command as Task 1 Step 3 with this `-only-testing`).
Expected: FAIL — `crossfadeGains` / `rate(forTempoPercent:)` not found.

- [ ] **Step 3: Implement (append to DSP.swift)**

Add to `Sources/Audio/DSP.swift`:

```swift
/// Equal-power crossfade. x in [0,1]: 0 = full deck A, 1 = full deck B.
func crossfadeGains(_ x: Double) -> (a: Float, b: Float) {
    let clamped = min(max(x, 0), 1)
    let angle = clamped * (.pi / 2)
    return (a: Float(cos(angle)), b: Float(sin(angle)))
}

/// Tempo percent (e.g. +8) -> playback rate multiplier (1.08). Vinyl-style: pitch and tempo move together.
func rate(forTempoPercent percent: Double) -> Double {
    1.0 + percent / 100.0
}
```

- [ ] **Step 4: Run, verify pass**

Run: same as Step 2. Expected: PASS (3 tests).

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat(audio): equal-power crossfade and tempo-to-rate mapping"
```

---

## Task 3: Waveform binning

**Files:**
- Create: `Sources/Audio/WaveformBin.swift`
- Modify: `Sources/Audio/DSP.swift`
- Test: `Tests/BinningTests.swift`

- [ ] **Step 1: Write the value type**

`Sources/Audio/WaveformBin.swift`:

```swift
import Foundation

/// Min/max amplitude of one slice of audio, used to draw a waveform column.
struct WaveformBin: Equatable, Sendable {
    var min: Float
    var max: Float
}
```

- [ ] **Step 2: Write the failing test**

`Tests/BinningTests.swift`:

```swift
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

    func testRaggedTailBin() {
        let mono: [Float] = [0.3, 0.4, 0.7] // 3 frames, 2 per bin -> 2 bins (last ragged)
        let bins = mono.withUnsafeBufferPointer {
            computeWaveformBins($0.baseAddress!, frameCount: 3, framesPerBin: 2)
        }
        XCTAssertEqual(bins.count, 2)
        XCTAssertEqual(bins[1], WaveformBin(min: 0.7, max: 0.7))
    }
}
```

- [ ] **Step 3: Run, verify fail**

Run: `xcodebuild ... test -only-testing:DJAppTests/BinningTests`. Expected: FAIL — `computeWaveformBins` not found.

- [ ] **Step 4: Implement (append to DSP.swift)**

Add to `Sources/Audio/DSP.swift`:

```swift
import Accelerate

/// Reduce a mono float buffer into min/max bins for waveform drawing.
func computeWaveformBins(_ ptr: UnsafePointer<Float>, frameCount: Int, framesPerBin: Int) -> [WaveformBin] {
    guard frameCount > 0, framesPerBin > 0 else { return [] }
    let binCount = (frameCount + framesPerBin - 1) / framesPerBin
    var bins = [WaveformBin]()
    bins.reserveCapacity(binCount)
    var start = 0
    while start < frameCount {
        let len = vDSP_Length(Swift.min(framesPerBin, frameCount - start))
        var minV: Float = 0
        var maxV: Float = 0
        vDSP_minv(ptr + start, 1, &minV, len)
        vDSP_maxv(ptr + start, 1, &maxV, len)
        bins.append(WaveformBin(min: minV, max: maxV))
        start += framesPerBin
    }
    return bins
}

/// Frames-per-bin for a target bins-per-second resolution.
func framesPerBin(binsPerSecond: Double, sampleRate: Double) -> Int {
    max(1, Int((sampleRate / binsPerSecond).rounded()))
}
```

- [ ] **Step 5: Run, verify pass**

Run: same as Step 3. Expected: PASS (2 tests).

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat(audio): waveform min/max binning via vDSP"
```

---

## Task 4: TrackBuffer (raw float storage + read)

**Files:**
- Create: `Sources/Audio/TrackBuffer.swift`
- Test: `Tests/TrackBufferTests.swift`

`TrackBuffer` owns raw (malloc'd) per-channel float storage so the render thread reads via stable `UnsafePointer`s with no ARC/array overhead. It frees on deinit.

- [ ] **Step 1: Write the failing test**

`Tests/TrackBufferTests.swift`:

```swift
import XCTest
@testable import DJApp

final class TrackBufferTests: XCTestCase {
    func testStoresFramesAndReads() {
        let buf = TrackBuffer(channelCount: 2, frameCount: 3, sampleRate: 44100)
        buf.copyChannel(0, from: [0, 2, 4])
        buf.copyChannel(1, from: [1, 3, 5])
        XCTAssertEqual(buf.frameCount, 3)
        XCTAssertEqual(buf.channelPointer(0)[1], 2)
        XCTAssertEqual(buf.channelPointer(1)[2], 5)
    }

    func testMonoMixAverages() {
        let buf = TrackBuffer(channelCount: 2, frameCount: 2, sampleRate: 44100)
        buf.copyChannel(0, from: [0, 10])
        buf.copyChannel(1, from: [0, 20])
        let mono = buf.monoMix()
        XCTAssertEqual(mono, [0, 15])
    }

    func testDurationSeconds() {
        let buf = TrackBuffer(channelCount: 1, frameCount: 44100, sampleRate: 44100)
        XCTAssertEqual(buf.durationSeconds, 1.0, accuracy: 1e-9)
    }
}
```

- [ ] **Step 2: Run, verify fail**

Run: `xcodebuild ... test -only-testing:DJAppTests/TrackBufferTests`. Expected: FAIL — `TrackBuffer` not found.

- [ ] **Step 3: Implement**

`Sources/Audio/TrackBuffer.swift`:

```swift
import Foundation

/// Decoded audio held as raw per-channel float buffers. Read-only on the audio thread.
final class TrackBuffer: @unchecked Sendable {
    let channelCount: Int
    let frameCount: Int
    let sampleRate: Double
    private let channels: [UnsafeMutablePointer<Float>]

    init(channelCount: Int, frameCount: Int, sampleRate: Double) {
        self.channelCount = channelCount
        self.frameCount = frameCount
        self.sampleRate = sampleRate
        self.channels = (0..<channelCount).map { _ in
            let p = UnsafeMutablePointer<Float>.allocate(capacity: max(1, frameCount))
            p.initialize(repeating: 0, count: max(1, frameCount))
            return p
        }
    }

    deinit { for p in channels { p.deinitialize(count: max(1, frameCount)); p.deallocate() } }

    func copyChannel(_ index: Int, from samples: [Float]) {
        precondition(samples.count <= frameCount)
        channels[index].update(from: samples, count: samples.count)
    }

    func channelPointer(_ index: Int) -> UnsafePointer<Float> {
        UnsafePointer(channels[min(index, channelCount - 1)])
    }

    var durationSeconds: Double { Double(frameCount) / sampleRate }

    /// Average of all channels (used for waveform binning).
    func monoMix() -> [Float] {
        var out = [Float](repeating: 0, count: frameCount)
        for c in 0..<channelCount {
            let p = channels[c]
            for i in 0..<frameCount { out[i] += p[i] }
        }
        let inv = Float(1) / Float(channelCount)
        for i in 0..<frameCount { out[i] *= inv }
        return out
    }
}
```

- [ ] **Step 4: Run, verify pass**

Run: same as Step 2. Expected: PASS (3 tests).

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat(audio): TrackBuffer raw float storage with mono mix"
```

---

## Task 5: Demo loop generator (synthesized WAV)

**Files:**
- Create: `Sources/Audio/DemoLoopGenerator.swift`
- Test: `Tests/DemoLoopGeneratorTests.swift`

Generates short royalty-free loops at runtime (and a dev entry to write them to disk for committing into `Resources/DemoLoops`). Produces an `AVAudioFile`-readable WAV in a temp dir so `TrackLoader` can be tested against a real file.

- [ ] **Step 1: Write the failing test**

`Tests/DemoLoopGeneratorTests.swift`:

```swift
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
```

- [ ] **Step 2: Run, verify fail**

Run: `xcodebuild ... test -only-testing:DJAppTests/DemoLoopGeneratorTests`. Expected: FAIL — `DemoLoopGenerator` not found.

- [ ] **Step 3: Implement**

`Sources/Audio/DemoLoopGenerator.swift`:

```swift
import AVFAudio
import Foundation

/// Synthesizes simple royalty-free loops so the app is mixable with no copyrighted audio.
enum DemoLoopGenerator {
    /// A four-on-the-floor kick + offbeat hat loop, written as a 44.1k/16-bit stereo WAV.
    static func writeFourOnFloor(to url: URL, bpm: Double, bars: Int) throws {
        let sr = 44_100.0
        let beats = bars * 4
        let secondsPerBeat = 60.0 / bpm
        let totalFrames = Int(secondsPerBeat * Double(beats) * sr)
        var mono = [Float](repeating: 0, count: totalFrames)

        // Kick on every beat: short pitch-dropping sine with fast decay.
        for b in 0..<beats {
            let start = Int(Double(b) * secondsPerBeat * sr)
            let len = Int(0.18 * sr)
            for i in 0..<len where start + i < totalFrames {
                let t = Double(i) / sr
                let env = exp(-t * 30)
                let freq = 120.0 * exp(-t * 12) + 45
                mono[start + i] += Float(sin(2 * .pi * freq * t) * env * 0.9)
            }
        }
        // Hats on offbeats: short noise burst.
        var rng = SystemRandomNumberGenerator()
        for b in 0..<beats {
            let start = Int((Double(b) + 0.5) * secondsPerBeat * sr)
            let len = Int(0.04 * sr)
            for i in 0..<len where start + i < totalFrames {
                let t = Double(i) / sr
                let env = exp(-t * 80)
                let noise = Float.random(in: -1...1, using: &rng)
                mono[start + i] += noise * Float(env) * 0.25
            }
        }
        // Normalize to avoid clipping.
        let peak = mono.map { abs($0) }.max() ?? 1
        if peak > 0 { for i in mono.indices { mono[i] /= peak } }

        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sr,
                                   channels: 2, interleaved: false)!
        let file = try AVAudioFile(forWriting: url,
                                   settings: [AVFormatIDKey: kAudioFormatLinearPCM,
                                              AVSampleRateKey: sr,
                                              AVNumberOfChannelsKey: 2,
                                              AVLinearPCMBitDepthKey: 16,
                                              AVLinearPCMIsFloatKey: false])
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalFrames))!
        buf.frameLength = AVAudioFrameCount(totalFrames)
        for ch in 0..<2 {
            let dst = buf.floatChannelData![ch]
            mono.withUnsafeBufferPointer { dst.update(from: $0.baseAddress!, count: totalFrames) }
        }
        try file.write(from: buf)
    }
}
```

- [ ] **Step 4: Run, verify pass**

Run: same as Step 2. Expected: PASS (1 test).

- [ ] **Step 5: Generate the committed demo loops**

Add a temporary test that writes the two loops into `Sources/Resources/DemoLoops/`, run it once, then delete the test. Create `Tests/_GenerateLoops.swift`:

```swift
import XCTest
@testable import DJApp

final class _GenerateLoops: XCTestCase {
    func testGenerate() throws {
        let dir = URL(fileURLWithPath: #filePath)            // Tests/_GenerateLoops.swift
            .deletingLastPathComponent().deletingLastPathComponent() // repo root
            .appendingPathComponent("Sources/Resources/DemoLoops")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try DemoLoopGenerator.writeFourOnFloor(to: dir.appendingPathComponent("house_124.wav"), bpm: 124, bars: 4)
        try DemoLoopGenerator.writeFourOnFloor(to: dir.appendingPathComponent("techno_128.wav"), bpm: 128, bars: 4)
    }
}
```

Run: `xcodebuild ... test -only-testing:DJAppTests/_GenerateLoops`. Then delete the file: `rm Tests/_GenerateLoops.swift`. Confirm `Sources/Resources/DemoLoops/house_124.wav` and `techno_128.wav` exist.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat(audio): synthesized demo loop generator + bundled demo loops"
```

---

## Task 6: TrackLoader (decode + convert + bins)

**Files:**
- Create: `Sources/Audio/TrackLoader.swift`
- Test: `Tests/TrackLoaderTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/TrackLoaderTests.swift`:

```swift
import XCTest
@testable import DJApp

final class TrackLoaderTests: XCTestCase {
    func testLoadsGeneratedWav() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("load_\(UUID().uuidString).wav")
        try DemoLoopGenerator.writeFourOnFloor(to: url, bpm: 120, bars: 1) // ~2s
        defer { try? FileManager.default.removeItem(at: url) }

        let loaded = try await TrackLoader.load(url: url, binsPerSecond: 200)

        XCTAssertEqual(loaded.buffer.sampleRate, EngineFormat.sampleRate, accuracy: 1)
        XCTAssertEqual(loaded.buffer.channelCount, EngineFormat.channelCount)
        XCTAssertGreaterThan(loaded.buffer.frameCount, 0)
        XCTAssertEqual(loaded.durationSeconds, loaded.buffer.durationSeconds, accuracy: 1e-6)
        // ~2 seconds at 200 bins/s -> ~400 bins.
        XCTAssertGreaterThan(loaded.bins.count, 300)
    }

    func testThrowsOnMissingFile() async {
        let url = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString).wav")
        do {
            _ = try await TrackLoader.load(url: url, binsPerSecond: 200)
            XCTFail("expected throw")
        } catch { /* expected */ }
    }
}
```

- [ ] **Step 2: Run, verify fail**

Run: `xcodebuild ... test -only-testing:DJAppTests/TrackLoaderTests`. Expected: FAIL — `TrackLoader` / `LoadedTrack` not found.

- [ ] **Step 3: Implement**

`Sources/Audio/TrackLoader.swift`:

```swift
import AVFAudio
import Foundation

struct TrackMetadata: Equatable, Sendable {
    var title: String
    var artist: String
}

struct LoadedTrack: Sendable {
    let buffer: TrackBuffer
    let bins: [WaveformBin]
    let metadata: TrackMetadata
    var durationSeconds: Double { buffer.durationSeconds }
}

enum TrackLoadError: Error { case decodeFailed, emptyFile }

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
            let bins = mono.withUnsafeBufferPointer {
                computeWaveformBins($0.baseAddress!, frameCount: frames, framesPerBin: fpb)
            }

            let name = url.deletingPathExtension().lastPathComponent
            return LoadedTrack(buffer: track, bins: bins,
                               metadata: TrackMetadata(title: name, artist: "Unknown"))
        }.value
    }
}
```

- [ ] **Step 4: Run, verify pass**

Run: same as Step 2. Expected: PASS (2 tests).

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat(audio): TrackLoader decode/convert to engine format + bins"
```

---

## Task 7: Deck (real-time source node + EQ + gain)

**Files:**
- Create: `Sources/Audio/Deck.swift`

This task is integration-heavy and not unit-tested (audio nodes need a running engine). It is verified via `AudioGraph` manual testing in Task 17. The real-time contract: the render block reads only atomics and raw pointers; the current `TrackBuffer` (and the one before it) are retained on the main thread so storage outlives any in-flight render.

- [ ] **Step 1: Implement Deck**

`Sources/Audio/Deck.swift`:

```swift
import AVFAudio
import Synchronization

/// One playback deck: a source node feeding a 3-band EQ and a gain (mixer) node.
final class Deck: @unchecked Sendable {
    let sourceNode: AVAudioSourceNode
    let eq: AVAudioUnitEQ
    let gain: AVAudioMixerNode

    // Real-time state (read on the audio thread).
    private let playhead = AtomicDouble(0)         // current frame index
    private let rateValue = AtomicDouble(1)
    private let playing = Atomic<Bool>(false)
    private let frameCount = Atomic<Int>(0)
    private let bufLBits = Atomic<UInt>(0)         // UnsafePointer<Float> bit pattern, channel 0
    private let bufRBits = Atomic<UInt>(0)         // channel 1

    // Keep storage alive past the render thread (current + previous load).
    private var currentBuffer: TrackBuffer?
    private var previousBuffer: TrackBuffer?

    init() {
        let eqUnit = AVAudioUnitEQ(numberOfBands: 3)
        eqUnit.bands[0].filterType = .lowShelf
        eqUnit.bands[0].frequency = 120;  eqUnit.bands[0].bypass = false
        eqUnit.bands[1].filterType = .parametric
        eqUnit.bands[1].frequency = 1_000; eqUnit.bands[1].bandwidth = 1.0; eqUnit.bands[1].bypass = false
        eqUnit.bands[2].filterType = .highShelf
        eqUnit.bands[2].frequency = 5_000; eqUnit.bands[2].bypass = false
        self.eq = eqUnit
        self.gain = AVAudioMixerNode()

        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                   sampleRate: EngineFormat.sampleRate,
                                   channels: AVAudioChannelCount(EngineFormat.channelCount),
                                   interleaved: false)!

        // Capture only Atomics (classes / Sendable structs) — no per-call ARC of `self`'s buffers.
        let playhead = self.playhead
        let rateValue = self.rateValue
        let playing = self.playing
        let frameCount = self.frameCount
        let bufLBits = self.bufLBits
        let bufRBits = self.bufRBits

        self.sourceNode = AVAudioSourceNode(format: format) { _, _, frames, abl in
            let ablPtr = UnsafeMutableAudioBufferListPointer(abl)
            let n = Int(frames)
            let isPlaying = playing.load(ordering: .acquire)
            let count = frameCount.load(ordering: .acquire)
            let lRaw = UInt(bitPattern: 0) == bufLBits.load(ordering: .acquire) ? nil
                : UnsafePointer<Float>(bitPattern: bufLBits.load(ordering: .acquire))
            let rRaw = UnsafePointer<Float>(bitPattern: bufRBits.load(ordering: .acquire))

            if !isPlaying || count == 0 || lRaw == nil {
                for b in ablPtr { memset(b.mData, 0, Int(b.mDataByteSize)) }
                return noErr
            }
            let left = lRaw!
            let right = rRaw ?? lRaw!
            let rate = rateValue.load()
            var pos = playhead.load()

            let out0 = ablPtr[0].mData!.assumingMemoryBound(to: Float.self)
            let out1 = ablPtr.count > 1 ? ablPtr[1].mData!.assumingMemoryBound(to: Float.self) : out0

            for i in 0..<n {
                if pos > Double(count - 1) {
                    out0[i] = 0; out1[i] = 0
                    continue
                }
                out0[i] = interpolatedSample(left, frameCount: count, at: pos)
                out1[i] = interpolatedSample(right, frameCount: count, at: pos)
                pos += rate
            }
            playhead.store(pos)
            if pos > Double(count - 1) { playing.store(false, ordering: .release) }
            return noErr
        }
    }

    // MARK: - Main-thread control

    /// Replace the deck's audio. Stops playback first so the render thread sees silence during the swap.
    func load(_ buffer: TrackBuffer) {
        playing.store(false, ordering: .release)
        frameCount.store(0, ordering: .release)   // render now outputs silence
        previousBuffer = currentBuffer            // keep prior storage alive one load deep
        currentBuffer = buffer
        bufLBits.store(UInt(bitPattern: Int(bitPattern: buffer.channelPointer(0))), ordering: .release)
        bufRBits.store(UInt(bitPattern: Int(bitPattern: buffer.channelPointer(min(1, buffer.channelCount - 1)))), ordering: .release)
        playhead.store(0)
        frameCount.store(buffer.frameCount, ordering: .release)
    }

    func play()  { if currentBuffer != nil { playing.store(true, ordering: .release) } }
    func pause() { playing.store(false, ordering: .release) }
    func cueToStart() { playhead.store(0) }

    func setRate(_ r: Double) { rateValue.store(r) }
    func setEQ(low: Float, mid: Float, high: Float) {
        eq.bands[0].gain = low; eq.bands[1].gain = mid; eq.bands[2].gain = high
    }
    func setGain(_ g: Float) { gain.outputVolume = g }

    var isPlaying: Bool { playing.load(ordering: .acquire) }
    var currentFrame: Double { playhead.load() }
    var totalFrames: Int { frameCount.load(ordering: .acquire) }
    var positionSeconds: Double { currentFrame / EngineFormat.sampleRate }
    var durationSeconds: Double { Double(totalFrames) / EngineFormat.sampleRate }
}
```

- [ ] **Step 2: Verify it compiles**

Run: `xcodebuild -project DJApp.xcodeproj -scheme DJApp -destination 'generic/platform=iOS Simulator' build`.
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add -A
git commit -m "feat(audio): Deck source node with EQ, gain, real-time-safe buffer swap"
```

---

## Task 8: AudioGraph (engine + session + two decks)

**Files:**
- Create: `Sources/Audio/AudioGraph.swift`

- [ ] **Step 1: Implement AudioGraph**

`Sources/Audio/AudioGraph.swift`:

```swift
import AVFAudio
import Foundation

/// Owns the engine, audio session, and the two decks; wires each deck -> EQ -> gain -> main mixer.
final class AudioGraph: @unchecked Sendable {
    let engine = AVAudioEngine()
    let deckA = Deck()
    let deckB = Deck()

    init() {
        configureSession()
        attachAndConnect(deckA)
        attachAndConnect(deckB)
        observeNotifications()
    }

    private func attachAndConnect(_ deck: Deck) {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                   sampleRate: EngineFormat.sampleRate,
                                   channels: AVAudioChannelCount(EngineFormat.channelCount),
                                   interleaved: false)!
        engine.attach(deck.sourceNode)
        engine.attach(deck.eq)
        engine.attach(deck.gain)
        engine.connect(deck.sourceNode, to: deck.eq, format: format)
        engine.connect(deck.eq, to: deck.gain, format: format)
        engine.connect(deck.gain, to: engine.mainMixerNode, format: format)
    }

    private func configureSession() {
        #if !targetEnvironment(macCatalyst) && os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        #endif
    }

    func start() throws {
        engine.prepare()
        try engine.start()
    }

    func stop() { engine.stop() }

    private func observeNotifications() {
        #if os(iOS)
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handleInterruption(_:)),
                       name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleRouteChange(_:)),
                       name: AVAudioSession.routeChangeNotification, object: nil)
        #endif
    }

    @objc private func handleInterruption(_ note: Notification) {
        deckA.pause(); deckB.pause()
    }

    @objc private func handleRouteChange(_ note: Notification) {
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        if reason == .oldDeviceUnavailable { deckA.pause(); deckB.pause() }
    }
}
```

- [ ] **Step 2: Verify it compiles**

Run: `xcodebuild ... -destination 'generic/platform=iOS Simulator' build`. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add -A
git commit -m "feat(audio): AudioGraph engine/session wiring + interruption handling"
```

---

## Task 9: DeckViewModel

**Files:**
- Create: `Sources/State/DeckViewModel.swift`

Bridges UI ↔ a `Deck`. Holds published UI state; pushes control changes down; pulls position via `refresh()` (called by the app's `CADisplayLink`).

- [ ] **Step 1: Implement DeckViewModel**

`Sources/State/DeckViewModel.swift`:

```swift
import SwiftUI

@MainActor
final class DeckViewModel: ObservableObject, Identifiable {
    enum LoadState: Equatable { case empty, loading, loaded, failed(String) }

    let id: String
    private let deck: Deck

    @Published var metadata = TrackMetadata(title: "No Track", artist: "—")
    @Published var loadState: LoadState = .empty
    @Published private(set) var isPlaying = false
    @Published private(set) var positionSeconds: Double = 0
    @Published private(set) var durationSeconds: Double = 0
    @Published var bins: [WaveformBin] = []

    @Published var tempoPercent: Double = 0 { didSet { deck.setRate(rate(forTempoPercent: tempoPercent)) } }
    @Published var eqLow: Double = 0  { didSet { pushEQ() } }
    @Published var eqMid: Double = 0  { didSet { pushEQ() } }
    @Published var eqHigh: Double = 0 { didSet { pushEQ() } }
    /// Per-deck volume [0,1]; combined with the crossfader by MixerViewModel.
    @Published var volume: Double = 1 { didSet { onVolumeChange?(self) } }

    /// Set by MixerViewModel to recompute combined gain when volume changes.
    var onVolumeChange: ((DeckViewModel) -> Void)?

    init(id: String, deck: Deck) { self.id = id; self.deck = deck }

    func load(url: URL) {
        loadState = .loading
        Task {
            do {
                let loaded = try await TrackLoader.load(url: url, binsPerSecond: 200)
                deck.load(loaded.buffer)
                metadata = loaded.metadata
                bins = loaded.bins
                durationSeconds = loaded.durationSeconds
                positionSeconds = 0
                isPlaying = false
                loadState = .loaded
            } catch {
                loadState = .failed(String(describing: error))
            }
        }
    }

    func togglePlay() {
        guard loadState == .loaded else { return }
        if deck.isPlaying { deck.pause() } else { deck.play() }
        isPlaying = deck.isPlaying
    }

    func cue() { deck.cueToStart(); deck.pause(); isPlaying = false; positionSeconds = 0 }

    /// Called ~60Hz by the app to mirror the audio-thread playhead into published state.
    func refresh() {
        positionSeconds = deck.positionSeconds
        if isPlaying != deck.isPlaying { isPlaying = deck.isPlaying }
    }

    /// Combined gain set by the mixer (crossfader * volume).
    func applyGain(_ g: Float) { deck.setGain(g) }

    private func pushEQ() {
        deck.setEQ(low: Float(eqLow), mid: Float(eqMid), high: Float(eqHigh))
    }
}
```

- [ ] **Step 2: Verify it compiles**

Run: `xcodebuild ... -destination 'generic/platform=iOS Simulator' build`. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add -A
git commit -m "feat(state): DeckViewModel bridging UI and Deck"
```

---

## Task 10: MixerViewModel

**Files:**
- Create: `Sources/State/MixerViewModel.swift`

- [ ] **Step 1: Implement MixerViewModel**

`Sources/State/MixerViewModel.swift`:

```swift
import SwiftUI

@MainActor
final class MixerViewModel: ObservableObject {
    @Published var crossfader: Double = 0.5 { didSet { applyGains() } }

    private let deckA: DeckViewModel
    private let deckB: DeckViewModel

    init(deckA: DeckViewModel, deckB: DeckViewModel) {
        self.deckA = deckA
        self.deckB = deckB
        deckA.onVolumeChange = { [weak self] _ in self?.applyGains() }
        deckB.onVolumeChange = { [weak self] _ in self?.applyGains() }
        applyGains()
    }

    /// Combine equal-power crossfade with each deck's own volume and push to the audio gains.
    func applyGains() {
        let g = crossfadeGains(crossfader)
        deckA.applyGain(g.a * Float(deckA.volume))
        deckB.applyGain(g.b * Float(deckB.volume))
    }
}
```

- [ ] **Step 2: Verify it compiles**

Run: `xcodebuild ... -destination 'generic/platform=iOS Simulator' build`. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add -A
git commit -m "feat(state): MixerViewModel crossfader + per-deck gain"
```

---

## Task 11: Library (TrackRef, TrackSource, LibraryViewModel)

**Files:**
- Create: `Sources/State/TrackRef.swift`
- Create: `Sources/State/TrackSource.swift`
- Create: `Sources/State/LibraryViewModel.swift`

- [ ] **Step 1: Implement TrackRef + TrackSource**

`Sources/State/TrackRef.swift`:

```swift
import Foundation

/// A track the library can load. `url` resolves to a local, mixable file.
struct TrackRef: Identifiable, Equatable, Codable, Sendable {
    var id: String
    var title: String
    var url: URL
    var isBundled: Bool
}
```

`Sources/State/TrackSource.swift`:

```swift
import Foundation

/// Abstracts where tracks come from. A future SpotifyBrowseSource conforms here (browse only).
protocol TrackSource {
    func tracks() -> [TrackRef]
}

/// Bundled demo loops + user-imported files (persisted in Application Support).
struct LocalTrackSource: TrackSource {
    let imported: [TrackRef]

    func tracks() -> [TrackRef] {
        bundledLoops() + imported
    }

    private func bundledLoops() -> [TrackRef] {
        ["house_124", "techno_128"].compactMap { name in
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav",
                                            subdirectory: "DemoLoops")
                ?? Bundle.main.url(forResource: name, withExtension: "wav") else { return nil }
            return TrackRef(id: name, title: name.replacingOccurrences(of: "_", with: " "),
                            url: url, isBundled: true)
        }
    }
}
```

- [ ] **Step 2: Implement LibraryViewModel**

`Sources/State/LibraryViewModel.swift`:

```swift
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class LibraryViewModel: ObservableObject {
    @Published private(set) var tracks: [TrackRef] = []

    private let supportDir: URL
    private let manifestURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        supportDir = base.appendingPathComponent("ImportedTracks", isDirectory: true)
        manifestURL = supportDir.appendingPathComponent("manifest.json")
        try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        tracks = LocalTrackSource(imported: loadImported()).tracks()
    }

    /// Copy a security-scoped picked file into the sandbox and register it.
    func importFile(_ picked: URL) {
        let needsStop = picked.startAccessingSecurityScopedResource()
        defer { if needsStop { picked.stopAccessingSecurityScopedResource() } }
        let dest = supportDir.appendingPathComponent(picked.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.copyItem(at: picked, to: dest)
            var imported = loadImported()
            let ref = TrackRef(id: dest.lastPathComponent,
                               title: dest.deletingPathExtension().lastPathComponent,
                               url: dest, isBundled: false)
            imported.removeAll { $0.id == ref.id }
            imported.append(ref)
            saveImported(imported)
            reload()
        } catch { /* surfaced by absence of new row; non-fatal */ }
    }

    private func loadImported() -> [TrackRef] {
        guard let data = try? Data(contentsOf: manifestURL),
              let refs = try? JSONDecoder().decode([TrackRef].self, from: data) else { return [] }
        // Drop refs whose files vanished.
        return refs.filter { FileManager.default.fileExists(atPath: $0.url.path) }
    }

    private func saveImported(_ refs: [TrackRef]) {
        if let data = try? JSONEncoder().encode(refs) { try? data.write(to: manifestURL) }
    }
}
```

- [ ] **Step 3: Verify it compiles**

Run: `xcodebuild ... -destination 'generic/platform=iOS Simulator' build`. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add -A
git commit -m "feat(state): library with bundled loops, import, persistence, TrackSource"
```

---

## Task 12: Reusable controls (Knob, Fader, Crossfader, Transport)

**Files:**
- Create: `Sources/UI/KnobView.swift`
- Create: `Sources/UI/FaderView.swift`
- Create: `Sources/UI/CrossfaderView.swift`
- Create: `Sources/UI/TransportControls.swift`

UI is verified by preview + manual run, not unit tests.

- [ ] **Step 1: KnobView (rotary EQ control)**

`Sources/UI/KnobView.swift`:

```swift
import SwiftUI

/// Rotary knob bound to a value in `range`. Drag vertically to change.
struct KnobView: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = -24...24
    var label: String

    private var fraction: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }
    private var angle: Angle { .degrees(-135 + 270 * fraction) }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().fill(.black.gradient).overlay(Circle().stroke(.gray.opacity(0.5)))
                Capsule().fill(.white).frame(width: 3, height: 12)
                    .offset(y: -10).rotationEffect(angle)
            }
            .frame(width: 44, height: 44)
            .gesture(DragGesture().onChanged { g in
                let delta = -g.translation.height / 120 * (range.upperBound - range.lowerBound)
                value = min(max(value + delta * 0.05, range.lowerBound), range.upperBound)
            })
            Text(label).font(.caption2).foregroundStyle(.gray)
        }
    }
}

#Preview { KnobView(value: .constant(0), label: "LOW").padding().background(.black) }
```

- [ ] **Step 2: FaderView (vertical slider)**

`Sources/UI/FaderView.swift`:

```swift
import SwiftUI

/// Vertical fader bound to a value in `range`.
struct FaderView: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var label: String = ""

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let frac = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .bottom) {
                Capsule().fill(.gray.opacity(0.3)).frame(width: 6)
                RoundedRectangle(cornerRadius: 3).fill(.white)
                    .frame(width: 28, height: 14)
                    .offset(y: -CGFloat(frac) * (h - 14))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let frac = 1 - min(max(g.location.y / h, 0), 1)
                value = range.lowerBound + Double(frac) * (range.upperBound - range.lowerBound)
            })
        }
    }
}

#Preview { FaderView(value: .constant(0.5)).frame(width: 50, height: 200).padding().background(.black) }
```

- [ ] **Step 3: CrossfaderView (horizontal)**

`Sources/UI/CrossfaderView.swift`:

```swift
import SwiftUI

struct CrossfaderView: View {
    @Binding var value: Double // 0 = A, 1 = B

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.gray.opacity(0.3)).frame(height: 6)
                RoundedRectangle(cornerRadius: 4).fill(.white)
                    .frame(width: 18, height: 30)
                    .offset(x: CGFloat(value) * (w - 18))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                value = min(max(g.location.x / w, 0), 1)
            })
        }
    }
}

#Preview { CrossfaderView(value: .constant(0.5)).frame(height: 40).padding().background(.black) }
```

- [ ] **Step 4: TransportControls (play/cue)**

`Sources/UI/TransportControls.swift`:

```swift
import SwiftUI

struct TransportControls: View {
    @ObservedObject var deck: DeckViewModel

    var body: some View {
        HStack(spacing: 16) {
            Button { deck.cue() } label: {
                Image(systemName: "backward.end.fill").font(.title2)
            }
            Button { deck.togglePlay() } label: {
                Image(systemName: deck.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.green)
            }
        }
        .foregroundStyle(.white)
        .disabled(deck.loadState != .loaded)
    }
}
```

- [ ] **Step 5: Verify it compiles**

Run: `xcodebuild ... -destination 'generic/platform=iOS Simulator' build`. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat(ui): reusable knob, fader, crossfader, transport controls"
```

---

## Task 13: WaveformView

**Files:**
- Create: `Sources/UI/WaveformView.swift`

- [ ] **Step 1: Implement WaveformView**

`Sources/UI/WaveformView.swift`:

```swift
import SwiftUI

/// Scrolling waveform: bins drawn as min/max columns, scrolled so the current
/// playback position sits under a fixed center playhead line.
struct WaveformView: View {
    var bins: [WaveformBin]
    var positionSeconds: Double
    var durationSeconds: Double
    var binsPerSecond: Double = 200
    var pixelsPerBin: CGFloat = 2
    var color: Color = .cyan

    var body: some View {
        Canvas { ctx, size in
            let midY = size.height / 2
            let centerX = size.width / 2
            let currentBin = positionSeconds * binsPerSecond
            // First visible bin so that `currentBin` maps to centerX.
            let firstVisible = currentBin - Double(centerX / pixelsPerBin)
            let visibleCount = Int(size.width / pixelsPerBin) + 2

            var path = Path()
            for k in 0..<visibleCount {
                let binIndex = Int(firstVisible) + k
                guard binIndex >= 0, binIndex < bins.count else { continue }
                let bin = bins[binIndex]
                let x = centerX + (CGFloat(binIndex) - CGFloat(currentBin)) * pixelsPerBin
                let top = midY - CGFloat(bin.max) * midY
                let bottom = midY - CGFloat(bin.min) * midY
                path.move(to: CGPoint(x: x, y: top))
                path.addLine(to: CGPoint(x: x, y: max(bottom, top + 1)))
            }
            ctx.stroke(path, with: .color(color), lineWidth: pixelsPerBin)

            // Center playhead line.
            var ph = Path()
            ph.move(to: CGPoint(x: centerX, y: 0))
            ph.addLine(to: CGPoint(x: centerX, y: size.height))
            ctx.stroke(ph, with: .color(.white.opacity(0.8)), lineWidth: 1)
        }
        .background(.black)
    }
}
```

- [ ] **Step 2: Verify it compiles**

Run: `xcodebuild ... -destination 'generic/platform=iOS Simulator' build`. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add -A
git commit -m "feat(ui): scrolling waveform Canvas view"
```

---

## Task 14: PlatterView

**Files:**
- Create: `Sources/UI/PlatterView.swift`

- [ ] **Step 1: Implement PlatterView**

`Sources/UI/PlatterView.swift`:

```swift
import SwiftUI

/// Spinning turntable platter. Angle derives from playback position (33⅓-ish look).
struct PlatterView: View {
    var positionSeconds: Double
    var isPlaying: Bool
    var artwork: Image?

    private var angle: Angle { .degrees(positionSeconds * 200) } // visual spin rate

    var body: some View {
        ZStack {
            Circle().fill(.black.gradient)
                .overlay(Circle().stroke(.gray.opacity(0.4), lineWidth: 2))
            ForEach(0..<24, id: \.self) { i in
                Capsule().fill(.gray.opacity(0.25))
                    .frame(width: 2, height: 8)
                    .offset(y: -110)
                    .rotationEffect(.degrees(Double(i) / 24 * 360))
            }
            (artwork ?? Image(systemName: "opticaldisc"))
                .resizable().scaledToFill()
                .frame(width: 120, height: 120)
                .clipShape(Circle())
            Circle().fill(.white).frame(width: 10, height: 10)
        }
        .rotationEffect(angle)
        .frame(width: 240, height: 240)
    }
}

#Preview { PlatterView(positionSeconds: 1, isPlaying: true, artwork: nil).padding().background(.black) }
```

- [ ] **Step 2: Verify it compiles**

Run: `xcodebuild ... -destination 'generic/platform=iOS Simulator' build`. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Commit**

```bash
git add -A
git commit -m "feat(ui): spinning platter view"
```

---

## Task 15: DeckView + LibraryView

**Files:**
- Create: `Sources/UI/DeckView.swift`
- Create: `Sources/UI/LibraryView.swift`

- [ ] **Step 1: Implement DeckView**

`Sources/UI/DeckView.swift`:

```swift
import SwiftUI

struct DeckView: View {
    @ObservedObject var deck: DeckViewModel
    var onBrowse: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            header
            PlatterView(positionSeconds: deck.positionSeconds,
                        isPlaying: deck.isPlaying, artwork: nil)
                .frame(maxHeight: 240)
            tempo
            eq
            HStack(spacing: 14) {
                TransportControls(deck: deck)
                FaderView(value: $deck.volume, label: "VOL").frame(width: 44)
            }
            .frame(height: 90)
        }
        .padding(10)
        .background(Color(white: 0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(deck.metadata.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                Text(deck.metadata.artist).font(.caption).foregroundStyle(.gray).lineLimit(1)
            }
            Spacer()
            Text(timeString).font(.system(.caption, design: .monospaced)).foregroundStyle(.green)
            Button(action: onBrowse) { Image(systemName: "music.note.list") }
                .foregroundStyle(.white)
        }
    }

    private var tempo: some View {
        HStack {
            Text("TEMPO").font(.caption2).foregroundStyle(.gray)
            Slider(value: $deck.tempoPercent, in: -8...8)
            Text(String(format: "%+.1f%%", deck.tempoPercent))
                .font(.system(.caption2, design: .monospaced)).foregroundStyle(.white)
        }
    }

    private var eq: some View {
        HStack(spacing: 18) {
            KnobView(value: $deck.eqHigh, label: "HIGH")
            KnobView(value: $deck.eqMid, label: "MID")
            KnobView(value: $deck.eqLow, label: "LOW")
        }
    }

    private var timeString: String {
        let remaining = max(0, deck.durationSeconds - deck.positionSeconds)
        return String(format: "-%01d:%02d", Int(remaining) / 60, Int(remaining) % 60)
    }
}
```

- [ ] **Step 2: Implement LibraryView**

`Sources/UI/LibraryView.swift`:

```swift
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @ObservedObject var library: LibraryViewModel
    var onPick: (TrackRef) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showImporter = false

    var body: some View {
        NavigationStack {
            List(library.tracks) { track in
                Button { onPick(track); dismiss() } label: {
                    HStack {
                        Image(systemName: track.isBundled ? "waveform" : "square.and.arrow.down")
                        Text(track.title)
                        Spacer()
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                Button { showImporter = true } label: { Image(systemName: "plus") }
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.audio, .mp3, .wav, .mpeg4Audio],
                          allowsMultipleSelection: false) { result in
                if case let .success(urls) = result, let url = urls.first {
                    library.importFile(url)
                }
            }
        }
    }
}
```

- [ ] **Step 3: Verify it compiles**

Run: `xcodebuild ... -destination 'generic/platform=iOS Simulator' build`. Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add -A
git commit -m "feat(ui): DeckView and LibraryView"
```

---

## Task 16: AppModel + adaptive DJView + position ticker

**Files:**
- Create: `Sources/App/AppModel.swift`
- Modify: `Sources/App/DJView.swift` (replace placeholder)
- Modify: `Sources/App/DJApp.swift` (inject AppModel, start engine)

- [ ] **Step 1: Implement AppModel (owns graph, view models, ticker)**

`Sources/App/AppModel.swift`:

```swift
import SwiftUI
import QuartzCore

@MainActor
final class AppModel: ObservableObject {
    let graph = AudioGraph()
    let deckA: DeckViewModel
    let deckB: DeckViewModel
    let mixer: MixerViewModel
    let library = LibraryViewModel()

    private var displayLink: CADisplayLink?

    init() {
        deckA = DeckViewModel(id: "A", deck: graph.deckA)
        deckB = DeckViewModel(id: "B", deck: graph.deckB)
        mixer = MixerViewModel(deckA: deckA, deckB: deckB)
    }

    func startAudioAndTicker() {
        try? graph.start()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func tick() {
        deckA.refresh()
        deckB.refresh()
    }
}
```

Note: `CADisplayLink` is available on iOS and Mac Catalyst. (Build target is Catalyst for macOS, so this is fine.)

- [ ] **Step 2: Replace DJView with the adaptive layout**

`Sources/App/DJView.swift`:

```swift
import SwiftUI

struct DJView: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var browsingDeck: DeckViewModel?

    var body: some View {
        Group {
            if hSize == .compact { compactLayout } else { regularLayout }
        }
        .background(Color.black.ignoresSafeArea())
        .sheet(item: Binding(get: { browsingDeck.map { IdentifiedDeck(deck: $0) } },
                             set: { browsingDeck = $0?.deck })) { wrapper in
            LibraryView(library: app.library) { ref in
                wrapper.deck.load(url: ref.url)
            }
        }
    }

    private var regularLayout: some View {
        HStack(spacing: 10) {
            DeckView(deck: app.deckA) { browsingDeck = app.deckA }.frame(maxWidth: .infinity)
            centerColumn.frame(width: 280)
            DeckView(deck: app.deckB) { browsingDeck = app.deckB }.frame(maxWidth: .infinity)
        }
        .padding(10)
    }

    private var compactLayout: some View {
        VStack(spacing: 8) {
            waveStack.frame(height: 120)
            DeckView(deck: app.deckA) { browsingDeck = app.deckA }
            crossfaderRow
            DeckView(deck: app.deckB) { browsingDeck = app.deckB }
        }
        .padding(8)
    }

    private var centerColumn: some View {
        VStack(spacing: 12) {
            waveStack
            crossfaderRow
        }
    }

    private var waveStack: some View {
        VStack(spacing: 6) {
            WaveformView(bins: app.deckA.bins, positionSeconds: app.deckA.positionSeconds,
                         durationSeconds: app.deckA.durationSeconds, color: .cyan)
            WaveformView(bins: app.deckB.bins, positionSeconds: app.deckB.positionSeconds,
                         durationSeconds: app.deckB.durationSeconds, color: .orange)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var crossfaderRow: some View {
        VStack(spacing: 2) {
            CrossfaderView(value: $app.mixer.crossfader).frame(height: 40)
            HStack { Text("A").foregroundStyle(.cyan); Spacer(); Text("B").foregroundStyle(.orange) }
                .font(.caption2)
        }
    }
}

/// Wrapper so a DeckViewModel can drive a `.sheet(item:)`.
private struct IdentifiedDeck: Identifiable {
    let deck: DeckViewModel
    var id: String { deck.id }
}
```

- [ ] **Step 3: Inject AppModel and start audio**

`Sources/App/DJApp.swift`:

```swift
import SwiftUI

@main
struct DJApp: App {
    @StateObject private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            DJView()
                .environmentObject(app)
                .onAppear { app.startAudioAndTicker() }
                .preferredColorScheme(.dark)
        }
    }
}
```

- [ ] **Step 4: Verify it compiles and launches**

Run:
```bash
xcodebuild -project DJApp.xcodeproj -scheme DJApp \
  -destination 'platform=iOS Simulator,name=iPhone 16' build
```
Expected: `** BUILD SUCCEEDED **`. Then run in Simulator (Xcode or `xcrun simctl`) to confirm the UI appears.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat(app): AppModel, adaptive DJView, CADisplayLink position ticker"
```

---

## Task 17: End-to-end manual verification

**Files:** none (manual + checklist).

- [ ] **Step 1: Run on the iOS Simulator**

```bash
xcodebuild -project DJApp.xcodeproj -scheme DJApp \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro Max' build
```
Open the built app in Simulator (or run from Xcode). 

- [ ] **Step 2: Verify the full mixing path**

Confirm each manually:
- App launches dark, two decks visible (iPad/regular: side-by-side; iPhone: stacked).
- Tap the browse icon on deck A → Library sheet → pick `house 124`. Waveform (cyan) populates; title shows.
- Press play on deck A → audio plays, platter spins, waveform scrolls under the center line, time counts down.
- Load `techno 128` on deck B, play it.
- Move the crossfader A↔B → relative loudness shifts (equal-power, no dropout at center).
- Move deck volume faders → per-deck loudness changes.
- Turn EQ knobs (LOW/MID/HIGH) → tone changes audibly.
- Move tempo slider → pitch+speed change together; waveform scroll rate changes.
- Cue button → returns deck to start and pauses.

- [ ] **Step 3: Verify import**

In Library, tap `+`, pick an mp3/wav from Files → it appears in the list and loads/plays.

- [ ] **Step 4: Verify macOS (Catalyst) build**

```bash
xcodebuild -project DJApp.xcodeproj -scheme DJApp -destination 'platform=macOS,variant=Mac Catalyst' build
```
Expected: `** BUILD SUCCEEDED **`. Launch and confirm audio + UI.

- [ ] **Step 5: Final commit / tag**

```bash
git add -A
git commit -m "docs: Milestone 1 verification checklist complete" --allow-empty
git tag m1-core-mixer
```

---

## Self-Review Notes (author)

- **Spec coverage:** decks ✓(T7/8), load bundled+import ✓(T5/6/11), play/pause/cue ✓(T9/12), crossfader+volume ✓(T2/10), tempo ✓(T2/9), waveform ✓(T3/13), 3-band EQ ✓(T7/9/12), master out ✓(T8), adaptive layout ✓(T16), error handling ✓(loadState failed path T9, session notifications T8), TrackSource for future Spotify ✓(T11), tests for pure fns ✓(T1-6), synthesized demo loops ✓(T5).
- **Deviation logged:** deployment iOS 18/macOS 15 (for `Synchronization.Atomic`); UI controls verified manually not via unit tests (standard for SwiftUI).
- **Known runtime risks to watch during execution:** (a) `AVAudioSourceNode` output channel layout on Catalyst; (b) Canvas waveform fps with two decks — Metal upgrade path documented in spec §6; (c) hand-rolled pbxproj — Task 0 Step 5/6 derisk it before any feature code.
```
