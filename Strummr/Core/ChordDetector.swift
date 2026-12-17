//
//  ChordDetector.swift
//  Strummr
//
//  Names the chord that best explains a set of sounding notes.
//
//  Input is a 12-slot "chroma" profile: how much of each pitch class is
//  sounding (weighted by duration), plus the lowest note. Every root ×
//  chord quality is scored by how much of the music its notes cover,
//  minus penalties for missing chord tones and for complexity, plus a
//  bonus when the bass note is the root.
//
//  The same detector will power Listen mode later — live audio just
//  produces the chroma profile a different way.
//

import Foundation

nonisolated struct ChordDetection: Hashable, Sendable {
    var chord: Chord
    /// Roughly 0…1.15. Around 1.1 is a clean, complete chord with its root in the bass.
    var score: Double
}

nonisolated struct ChordDetector: Sendable {
    var qualities: [ChordQuality] = ChordQuality.detectable

    /// A pitch class must make up at least this share of the sound to count as "present".
    var presenceThreshold = 0.03
    var bassIsRootBonus = 0.12
    var bassInChordBonus = 0.02
    var bassOutsideChordPenalty = 0.05
    var missingFifthPenalty = 0.05
    var missingTonePenalty = 0.2

    init() {}

    /// - Parameters:
    ///   - chroma: 12 weights, index 0 = C.
    ///   - bass: the lowest sounding pitch class, if known.
    func detect(chroma: [Double], bass: PitchClass?) -> ChordDetection? {
        rank(chroma: chroma, bass: bass).first
    }

    /// All candidate chords, best first.
    func rank(chroma: [Double], bass: PitchClass?) -> [ChordDetection] {
        precondition(chroma.count == 12, "Chroma must have 12 values")
        let total = chroma.reduce(0, +)
        guard total > 0 else { return [] }
        let share = chroma.map { $0 / total }

        var results: [ChordDetection] = []
        for rootValue in 0..<12 where share[rootValue] >= presenceThreshold {
            let root = PitchClass(rootValue)
            for quality in qualities {
                let tones = quality.intervals.map { root.transposed(by: $0) }

                let covered = tones.reduce(0.0) { $0 + share[$1.value] }
                var penalty = quality.complexity
                for (interval, tone) in zip(quality.intervals, tones) where share[tone.value] < presenceThreshold {
                    penalty += (interval == 7) ? missingFifthPenalty : missingTonePenalty
                }

                var bonus = 0.0
                var slashBass: PitchClass? = nil
                if let bass {
                    if bass == root {
                        bonus = bassIsRootBonus
                    } else if tones.contains(bass) {
                        bonus = bassInChordBonus
                        slashBass = bass
                    } else {
                        bonus = -bassOutsideChordPenalty
                    }
                }

                results.append(ChordDetection(
                    chord: Chord(root: root, quality: quality, bass: slashBass),
                    score: covered - penalty + bonus))
            }
        }

        // Best score first; on a tie, the simpler chord wins.
        return results.sorted {
            if abs($0.score - $1.score) > 1e-9 { return $0.score > $1.score }
            return $0.chord.quality.complexity < $1.chord.quality.complexity
        }
    }

    /// Convenience for tests and quick checks: detect from a list of pitch classes.
    func detect(pitchClasses: [PitchClass], bass: PitchClass? = nil) -> ChordDetection? {
        var chroma = Array(repeating: 0.0, count: 12)
        for pc in pitchClasses { chroma[pc.value] += 1 }
        return detect(chroma: chroma, bass: bass)
    }
}
