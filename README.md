# Strummr

Turn music into guitar chords, then write and play your own songs with them. A SwiftUI app for iPhone, iPad and Mac.

## What it does

- **Music to chords:** import sheet music (MusicXML), audio or video files, or ChordPro / chord-over-lyrics text. Strummr finds the chords, the key and the tempo, and suggests a capo.
- **Hears how a song is played:** a recording is detected as strummed, fingerpicked or one strum per chord, and starts on a matching pattern.
- **Song builder:** write lyrics, drop chords on words or between them, and play the song back with a synthesized guitar.
  - Strumming and fingerpicking patterns (4 to 8 counts, 8th or 16th notes), changeable at any point in the song
  - Pushes and late changes in 16ths, stops (N.C.), volume and crescendos, slowing down (rit.)
  - A Bars view showing every strum
  - Chord ideas by mood (happy, sad, dreamy, epic), including line clichés
  - A chord bank of the song's chords, with "try instead" ideas, swaps with undo/redo, and key changes
  - Copy, paste, select and hold-and-slide lines
- **Chord library** with diagrams for open, barre and movable shapes.
- **Tuner** using the microphone, with per-string reference tones (E A D G B E).
- **ChordPro extensions** (`{x_strummr_…}`) for strumming, picking, dynamics, holds and ritardando, so a song imports with its feel intact.

## Project layout

```
Strummr/          App source (SwiftUI views at the top level)
  Core/           Music theory, chord detection, parsing, song model
  Audio/          Guitar synth, song renderer, audio engine, tuner
StrummrTests/     Swift Testing tests
```

## Building

Requires Xcode 26 (Swift 6, default MainActor isolation).

This repository holds the source files only. To build:

1. In Xcode, create a new **Multiplatform App** named `Strummr` (bundle id `com.algonzales.Strummr`) with a test target.
2. Replace the generated groups' Swift files with the contents of `Strummr/` and `StrummrTests/`, keeping Xcode's `StrummrApp.swift` and `Assets.xcassets`.
3. Add microphone usage descriptions (`NSMicrophoneUsageDescription`) for the tuner.
4. Run. `⌘U` runs the tests.

## Staying in sync

Updates are pushed straight to `main`. To have them show up in Xcode on their own:

1. Clone the repo on your Mac and keep the Xcode project inside it: `Strummr.xcodeproj` at the top, with `StrummrApp.swift` and `Assets.xcassets` in `Strummr/`. If the `Strummr` group uses a synchronized folder (Xcode 16 and later), new source files are picked up without adding them to the target.
2. Turn on auto-pull once: `bash scripts/install-autopull.sh`. It pulls every minute in the background (fast-forward only, so it never overwrites your own changes). Turn it off with `bash scripts/install-autopull.sh --uninstall`.
