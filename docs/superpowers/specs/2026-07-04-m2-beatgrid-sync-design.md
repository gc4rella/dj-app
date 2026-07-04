# djay Clone — Milestone 2 Design: Beatgrid + True SYNC

**Date:** 2026-07-04
**Status:** Approved autonomously (user AFK; chose the recommended option from
the M1 spec's "later milestones" list — SYNC is the defining hobbyist feature).
**Scope:** Real BPM detection, beatgrids, phase-aligned SYNC, beat markers.

## 1. Problem

M1 (+ uncommitted follow-up work) already has: scratch, pitch nudge, cue
points, and a SYNC button that tempo-matches using a BPM parsed from the
track *filename* (`House_124` → 124). That means:

- Imported real music has **no BPM** → SYNC is dead exactly where it matters.
- SYNC matches tempo only — beats can still be half a beat apart (sounds bad).
- The waveform shows no beats, so manual beatmatching is ear-only.

## 2. Goal

One-tap SYNC that works on real, imported music: detect BPM and the beat
positions from the audio itself, align both tempo and phase, and show the
grid on the waveform.

## 3. Components

### 3.1 `Beatgrid` (Sources/Audio/Beatgrid.swift)

Value type, `Sendable`, pure math:

```swift
struct Beatgrid: Equatable, Sendable {
    var bpm: Double
    var firstBeatOffset: Double        // seconds to beat 0 (a downbeat)
    var secondsPerBeat: Double         // 60 / bpm
    func beatPhase(at seconds: Double) -> Double   // [0, 1)
    func nearestBeat(to seconds: Double) -> Double // seconds of nearest beat
    func beats(in range: ClosedRange<Double>) -> [(seconds: Double, isDownbeat: Bool)]
}
```

Downbeats are every 4th beat from beat 0 (4/4 assumption — fine for the
dance/pop material hobbyist DJs mix; constant tempo assumed, no tempo maps).

### 3.2 `BeatAnalyzer` (Sources/Audio/Beatgrid.swift or own file)

Offline analysis of decoded PCM (`TrackBuffer` channel 0), Accelerate only:

1. **Onset envelope** — 512-frame hops; per-hop energy via `vDSP_measqv`;
   half-wave-rectified first difference (energy flux); light smoothing.
2. **Tempo** — autocorrelation of the envelope over lags for 70–180 BPM;
   pick strongest peak with octave correction (if lag/2 or lag×2 scores
   within ~90% of the peak, prefer the candidate in 90–180 BPM).
3. **Phase** — with period P (hops), score each offset k ∈ [0, P) by summing
   envelope at k, k+P, k+2P…; best k → `firstBeatOffset`. Downbeat picked as
   the strongest of the 4 candidate beat-phases over bars.
4. Analyze at most the **first 60 s** (plenty for constant-tempo material,
   keeps analysis ≪ 1 s).

API: `static func analyze(buffer: TrackBuffer, sampleRate: Double) -> Beatgrid?`
Returns nil when no periodicity found (speech, ambient) — UI falls back
gracefully. Runs in a detached task after load; `TrackBuffer` is immutable
after decode so a read-only reference off-main is safe.

### 3.3 DeckViewModel integration

- `@Published private(set) var beatgrid: Beatgrid?`
- On successful load: seed grid instantly from filename BPM when present
  (offset 0 — demo loops start on the downbeat), then run the analyzer and
  replace with the detected grid.
- `effectiveBPM` prefers `beatgrid?.bpm` over `metadata.bpm`.
- Loading a new track cancels/ignores stale analysis (guard by load
  generation counter).

### 3.4 Phase-aligned SYNC

`sync(to other:)` becomes:

1. Tempo-match (existing): set `tempoPercent` so my effective BPM equals the
   other deck's (clamped ±8%).
2. Phase-align, only when **both decks are playing** and both have grids:
   wrap (otherPhase − myPhase) to [−0.5, 0.5) beats and seek my playhead by
   `deltaBeats × mySecondsPerBeat`. Small audible jump (≤ half a beat) is
   accepted for M2; a rate-ramp micro-nudge alignment (no jump) is a later
   refinement.

### 3.5 UI

- **Waveform beat markers:** vertical ticks at beat times in the visible
  window; downbeats taller/brighter. Drawn in the existing `Canvas`.
- **BPM badge:** shows detected BPM once analysis lands; while only the
  filename estimate exists, show it dimmed/with a `~` prefix; a subtle
  "analyzing" state during detection.

## 4. Error handling

- Analyzer returns nil → keep filename grid if any, else no grid; SYNC
  button stays disabled (existing `canSync` logic extended to use grids).
- Analysis is best-effort: failures never affect playback or loading.

## 5. Testing

- `BeatgridTests`: phase/nearestBeat/beats(in:) math.
- `BeatAnalyzerTests`: run on `DemoLoopGenerator` four-on-floor + groove
  loops at known BPMs (e.g. 118/124/128) → detected BPM within ±0.5; first
  beat offset within ±25 ms.
- `DeckViewModelTests`: sync sets tempo AND aligns phase (simulated decks
  with known grids); stale-analysis guard.

## 6. Out of scope (M3+)

Loops/hot-cue pads, FX, recording, key detection, tempo maps (variable BPM),
rate-ramp phase alignment, Spotify browse.
