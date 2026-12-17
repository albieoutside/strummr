//
//  VoicingFinder.swift
//  Strummr
//
//  Finds a playable shape for any chord by searching the fretboard.
//
//  For each 4-fret window up the neck, every string can be muted, open,
//  or fretted on a chord tone. A shape is kept only if:
//    • the lowest string played is the root,
//    • every essential chord tone is there (the 5th may be left out of big chords),
//    • muted strings are only at the edges (no skipping strings mid-strum),
//    • it fits in four frets and four fingers (a barre counts as one finger).
//  The easiest shape wins: low on the neck, few fingers, many ringing strings.
//

import Foundation

nonisolated enum VoicingFinder {
    /// Every root × chord type, searched once and kept.
    static let table: [Chord: GuitarVoicing] = {
        var result: [Chord: GuitarVoicing] = [:]
        for root in 0..<12 {
            for quality in ChordQuality.allCases {
                let chord = Chord(root: PitchClass(root), quality: quality)
                if let voicing = search(for: chord) { result[chord] = voicing }
            }
        }
        return result
    }()

    static func search(for chord: Chord, highestPosition: Int = 9) -> GuitarVoicing? {
        let openStrings = GuitarVoicings.openStrings
        let tones = Set(chord.pitchClasses.map(\.value))
        var required = tones
        if chord.quality.intervals.count >= 4, chord.quality.intervals.contains(7) {
            required.remove(chord.root.transposed(by: 7).value)
        }
        let minimumStrings = chord.quality.intervals.count <= 2 ? 2 : 4

        var best: (score: Double, frets: [Int?], barre: Int?)? = nil
        var frets = [Int?](repeating: nil, count: 6)

        for position in 0...highestPosition {
            let lowFret = max(1, position)
            let highFret = position + 3

            // What each string may do inside this window.
            let choices: [[Int?]] = (0..<6).map { string in
                var options: [Int?] = [nil]
                if tones.contains(openStrings[string] % 12) { options.append(0) }
                for fret in lowFret...highFret where tones.contains((openStrings[string] + fret) % 12) {
                    options.append(fret)
                }
                return options
            }

            func evaluate() {
                let sounded = (0..<6).filter { frets[$0] != nil }
                guard sounded.count >= minimumStrings,
                      let first = sounded.first,
                      let last = sounded.last,
                      sounded.count == last - first + 1,          // no muted strings in the middle
                      let bassFret = frets[first],
                      (openStrings[first] + bassFret) % 12 == chord.root.value else { return }

                var pitchClasses = Set<Int>()
                var pressed: [Int] = []
                var openCount = 0
                for string in sounded {
                    guard let fret = frets[string] else { continue }
                    pitchClasses.insert((openStrings[string] + fret) % 12)
                    if fret > 0 { pressed.append(fret) } else { openCount += 1 }
                }
                guard required.isSubset(of: pitchClasses) else { return }

                var fingers = pressed.count
                var barre: Int? = nil
                if let lowest = pressed.min(), let highest = pressed.max() {
                    guard highest - lowest <= 3 else { return }
                    let atLowest = sounded.filter { frets[$0] == lowest }
                    let openAbove = sounded.contains { $0 > atLowest[0] && frets[$0] == 0 }
                    if atLowest.count >= 2, !openAbove {
                        fingers -= atLowest.count - 1
                        barre = lowest
                    }
                }
                guard fingers <= 4 else { return }

                let neckPosition = Double(pressed.min() ?? 0)
                let score = neckPosition
                    + Double(fingers) * 0.5
                    - Double(sounded.count) * 0.35
                    - Double(openCount) * 0.25
                    + (barre != nil ? 0.6 : 0)
                if best == nil || score < best!.score {
                    best = (score, frets, barre)
                }
            }

            func visit(_ string: Int) {
                if string == 6 {
                    evaluate()
                    return
                }
                for option in choices[string] {
                    frets[string] = option
                    visit(string + 1)
                }
                frets[string] = nil
            }

            visit(0)
        }

        return best.map { GuitarVoicing(frets: $0.frets, barre: $0.barre) }
    }
}
