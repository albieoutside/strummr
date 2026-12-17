//
//  GuitarVoicings.swift
//  Strummr
//
//  Where to put your fingers: open-position shapes for the common chords,
//  movable barre shapes (E-shape and A-shape), and a fretboard search
//  (VoicingFinder) for everything else.
//  Every shape here is checked by the tests to contain exactly the right notes.
//

import Foundation

nonisolated struct GuitarVoicing: Hashable, Sendable {
    /// One entry per string, low E → high e. nil = don't play, 0 = open string.
    var frets: [Int?]
    /// Fret held down by the index finger across several strings, if any.
    var barre: Int?

    /// Lowest fret shown on a chord diagram (1 unless the shape sits higher up the neck).
    var firstFret: Int {
        let pressed = frets.compactMap { $0 }.filter { $0 > 0 }
        guard let highest = pressed.max(), highest > 4 else { return 1 }
        return pressed.min() ?? 1
    }

    /// MIDI notes this voicing sounds, low to high.
    var midiNotes: [Int] {
        zip(GuitarVoicings.openStrings, frets).compactMap { open, fret in fret.map { open + $0 } }
    }
}

nonisolated enum GuitarVoicings {
    /// Standard tuning, low E → high e.
    static let openStrings = [40, 45, 50, 55, 59, 64]
    static let stringNames = ["E", "A", "D", "G", "B", "e"]

    private static let x: Int? = nil

    /// Open-position shapes, keyed by guitar chord name.
    static let openShapes: [String: [Int?]] = [
        "C": [x, 3, 2, 0, 1, 0], "D": [x, x, 0, 2, 3, 2], "E": [0, 2, 2, 1, 0, 0],
        "G": [3, 2, 0, 0, 0, 3], "A": [x, 0, 2, 2, 2, 0],
        "Am": [x, 0, 2, 2, 1, 0], "Dm": [x, x, 0, 2, 3, 1], "Em": [0, 2, 2, 0, 0, 0],
        "A7": [x, 0, 2, 0, 2, 0], "B7": [x, 2, 1, 2, 0, 2], "C7": [x, 3, 2, 3, 1, 0],
        "D7": [x, x, 0, 2, 1, 2], "E7": [0, 2, 0, 1, 0, 0], "G7": [3, 2, 0, 0, 0, 1],
        "Am7": [x, 0, 2, 0, 1, 0], "Dm7": [x, x, 0, 2, 1, 1], "Em7": [0, 2, 0, 0, 0, 0],
        "Cmaj7": [x, 3, 2, 0, 0, 0], "Dmaj7": [x, x, 0, 2, 2, 2], "Fmaj7": [x, x, 3, 2, 1, 0],
        "Gmaj7": [3, 2, 0, 0, 0, 2], "Amaj7": [x, 0, 2, 1, 2, 0],
        "Asus2": [x, 0, 2, 2, 0, 0], "Asus4": [x, 0, 2, 2, 3, 0], "Dsus2": [x, x, 0, 2, 3, 0],
        "Dsus4": [x, x, 0, 2, 3, 3], "Esus4": [0, 2, 2, 2, 0, 0],
        "A6": [x, 0, 2, 2, 2, 2], "Am6": [x, 0, 2, 2, 1, 2],
        // 6th chords in open position (G6 is a G with the top string left open).
        "G6": [3, 2, 0, 0, 0, 0], "C6": [x, 3, 2, 2, 1, 0], "E6": [0, 2, 2, 1, 2, 0],
        "F": [1, 3, 3, 2, 1, 1], "Bm": [x, 2, 4, 4, 3, 2],
        "Cadd9": [x, 3, 2, 0, 3, 3], "Gadd9": [3, 0, 0, 2, 0, 3],
        "E5": [0, 2, 2, x, x, x], "A5": [x, 0, 2, 2, x, x], "D5": [x, x, 0, 2, 3, x],
        "E7sus4": [0, 2, 0, 2, 0, 0], "A7sus4": [x, 0, 2, 0, 3, 0],
        "Em9": [0, 2, 0, 0, 0, 2], "Am9": [x, 0, 5, 5, 0, 0],
        // Line clichés: the chord holds while one note slides a half step at a time.
        // D → Dmaj7 → D7 → D6 (B string 3 → 2 → 1 → 0)
        "D6": [x, x, 0, 2, 0, 2],
        // Bm → Bm(maj7) → Bm7 → Bm6 (G string 4 → 3 → 2 → 1)
        "BmMaj7": [x, 2, 4, 3, 3, 2], "Bm7": [x, 2, 4, 2, 3, 2], "Bm6": [x, 2, 4, 1, 3, 2],
        // Am, Em and Dm clichés (root sliding down)
        "AmMaj7": [x, 0, 2, 1, 1, 0], "EmMaj7": [0, 2, 1, 0, 0, 0], "Em6": [0, 2, 2, 0, 2, 0],
        "DmMaj7": [x, x, 0, 2, 2, 1], "Dm6": [x, x, 0, 2, 0, 1],
    ]

    private static let openBarres: [String: Int] = ["F": 1, "Bm": 2, "Bm7": 2, "BmMaj7": 2]

    /// How hard each open shape is for a beginner (1 = easiest). Anything else is a barre chord.
    static let easyShapes: [String: Double] = [
        "C": 1, "D": 1, "E": 1, "G": 1, "A": 1, "Am": 1, "Dm": 1, "Em": 1,
        "A7": 1, "B7": 1.5, "C7": 1.5, "D7": 1, "E7": 1, "G7": 1,
        "Am7": 1, "Dm7": 1, "Em7": 1,
        "Cmaj7": 1, "Dmaj7": 1.5, "Fmaj7": 1.5, "Gmaj7": 1.5, "Amaj7": 1.5,
        "Asus2": 1, "Asus4": 1, "Dsus2": 1, "Dsus4": 1, "Esus4": 1,
        "A6": 1.5, "Am6": 1.5, "G6": 1, "C6": 1.5, "E6": 1.5,
        "F": 2.5, "Bm": 2.5,
        "Cadd9": 1, "Gadd9": 1.5, "E5": 1, "A5": 1, "D5": 1,
        "E7sus4": 1, "A7sus4": 1, "Em9": 1.5, "Am9": 2,
    ]

    /// Barre shape with the root on the low E string (offsets from the barre fret).
    private static let eShape: [ChordQuality: [Int?]] = [
        .major: [0, 2, 2, 1, 0, 0], .minor: [0, 2, 2, 0, 0, 0],
        .dominant7: [0, 2, 0, 1, 0, 0], .minor7: [0, 2, 0, 0, 0, 0],
        .major7: [0, 2, 1, 1, 0, 0], .sus4: [0, 2, 2, 2, 0, 0],
        .major6: [0, 2, 2, 1, 2, 0], .minor6: [0, 2, 2, 0, 2, 0],
        .power5: [0, 2, 2, x, x, x],
    ]

    /// Barre shape with the root on the A string.
    private static let aShape: [ChordQuality: [Int?]] = [
        .major: [x, 0, 2, 2, 2, 0], .minor: [x, 0, 2, 2, 1, 0],
        .dominant7: [x, 0, 2, 0, 2, 0], .minor7: [x, 0, 2, 0, 1, 0],
        .major7: [x, 0, 2, 1, 2, 0], .sus2: [x, 0, 2, 2, 0, 0], .sus4: [x, 0, 2, 2, 3, 0],
        .minorMajor7: [x, 0, 2, 1, 1, 0],
        .halfDiminished7: [x, 0, 1, 0, 1, x], .diminished: [x, 0, 1, 2, 1, x],
        .major6: [x, 0, 2, 2, 2, 2], .minor6: [x, 0, 2, 2, 1, 2],
        .power5: [x, 0, 2, 2, x, x],
    ]

    /// A playable shape for the chord (the slash bass is ignored), or nil if there isn't one yet.
    static func voicing(for chord: Chord) -> GuitarVoicing? {
        let plain = Chord(root: chord.root, quality: chord.quality)
        if let shape = openShapes[plain.guitarSymbol] {
            return GuitarVoicing(frets: shape, barre: openBarres[plain.guitarSymbol])
        }

        var options: [GuitarVoicing] = []
        if let offsets = eShape[chord.quality] {
            options.append(movable(offsets, barreFret: fret(of: chord.root, onOpenString: 4)))
        }
        if let offsets = aShape[chord.quality] {
            options.append(movable(offsets, barreFret: fret(of: chord.root, onOpenString: 9)))
        }
        // Prefer whichever sits lower on the neck.
        if let movable = options.min(by: { ($0.barre ?? 0) < ($1.barre ?? 0) }) {
            return movable
        }
        // Everything else (add9, 9ths, aug, dim7…): search the fretboard.
        return VoicingFinder.table[plain]
    }

    /// Lower is easier. Barre chords ≈ 3.5, slash chords cost a little extra.
    static func difficulty(of chord: Chord) -> Double {
        let plain = Chord(root: chord.root, quality: chord.quality)
        var score = easyShapes[plain.guitarSymbol] ?? (voicing(for: plain) != nil ? 3.5 : 4.0)
        if [.augmented, .diminished, .diminished7, .halfDiminished7].contains(chord.quality) {
            score = max(score, 3.5)
        }
        if chord.bass != nil { score += 0.5 }
        return score
    }

    /// Fret 1–12 where `root` sits on a string tuned to `openPitchClass`.
    private static func fret(of root: PitchClass, onOpenString openPitchClass: Int) -> Int {
        let fret = PitchClass(root.value - openPitchClass).value
        return fret == 0 ? 12 : fret
    }

    private static func movable(_ offsets: [Int?], barreFret: Int) -> GuitarVoicing {
        GuitarVoicing(frets: offsets.map { $0.map { $0 + barreFret } }, barre: barreFret)
    }
}
