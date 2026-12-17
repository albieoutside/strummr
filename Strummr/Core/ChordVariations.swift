//
//  ChordVariations.swift
//  Strummr
//
//  "Try instead" ideas for a chord that's already in the song, for the chord bank:
//  other colors of the same chord (C → Cmaj7, Cadd9, Csus2, C6…, or Am → Am7, Am6…),
//  the same root in the other mode (C → Cm, Am → A), its relative major or minor
//  (C ↔ Am: they share two notes, so it fits the same melody), and a smoother bass
//  (C → C/E). Only chords Strummr can show and play are offered.
//

import Foundation

nonisolated struct ChordVariation: Identifiable, Hashable, Sendable {
    var chord: Chord
    /// What it does to the sound, in a few words.
    var reason: String

    var symbol: String { chord.guitarSymbol }
    var id: String { symbol }
}

nonisolated enum ChordVariations {
    private static let majorColors: [(ChordQuality, String)] = [
        (.major, "Plain and strong"),
        (.major7, "Dreamy and soft"),
        (.add9, "Sweet and open"),
        (.sus2, "Airy, floating"),
        (.sus4, "Hangs, wants to resolve"),
        (.major6, "Warm, a little vintage"),
        (.dominant7, "Bluesy pull toward the next chord"),
    ]

    private static let minorColors: [(ChordQuality, String)] = [
        (.minor, "Plain and dark"),
        (.minor7, "Softer, mellow"),
        (.minorAdd9, "Aching but pretty"),
        (.minor6, "Bittersweet"),
        (.minorMajor7, "Tense, cinematic"),
    ]

    private static let diminishedColors: [(ChordQuality, String)] = [
        (.diminished, "Uneasy, passing"),
        (.halfDiminished7, "Moody, jazzy"),
        (.diminished7, "Suspense"),
    ]

    /// Up to `limit` ideas, most useful first.
    static func ideas(for chord: Chord, limit: Int = 9) -> [ChordVariation] {
        let root = chord.root
        var ideas: [ChordVariation] = []
        func add(_ quality: ChordQuality, root: PitchClass = root, bass: PitchClass? = nil, _ reason: String) {
            ideas.append(ChordVariation(chord: Chord(root: root, quality: quality, bass: bass), reason: reason))
        }

        let intervals = Set(chord.quality.intervals.map { $0 % 12 })
        let isMinor = intervals.contains(3) && !intervals.contains(4)
        let isDiminished = intervals.contains(3) && intervals.contains(6) && !intervals.contains(7)

        // A slash chord: try it with the root back in the bass first.
        if chord.bass != nil { add(chord.quality, "Root back in the bass") }

        if isDiminished {
            for (quality, reason) in diminishedColors { add(quality, reason) }
            add(.major, "Plain major: no more tension")
        } else if isMinor {
            for (quality, reason) in minorColors { add(quality, reason) }
            add(.major, "Same root, but brighter")
            add(.major, root: root.transposed(by: 3), "Relative major: same notes, happier")
            if chord.bass == nil { add(.minor, bass: root.transposed(by: 3), "Smoother bass line") }
        } else {
            for (quality, reason) in majorColors { add(quality, reason) }
            add(.minor, "Same root, but sadder")
            add(.minor, root: root.transposed(by: 9), "Relative minor: same notes, sadder")
            if chord.bass == nil { add(.major, bass: root.transposed(by: 4), "Smoother bass line") }
        }

        var seen: Set<String> = [chord.guitarSymbol]
        return ideas
            .filter { GuitarVoicings.voicing(for: $0.chord) != nil }
            .filter { seen.insert($0.symbol).inserted }
            .prefix(limit)
            .map { $0 }
    }
}
