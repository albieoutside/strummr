//
//  CapoAdvisor.swift
//  Strummr
//
//  Tries every capo position and picks the one that turns the song's
//  chords into the easiest shapes. Example: Ab–Eb–Fm–Db with capo 1
//  becomes G–D–Em–C.
//

import Foundation

nonisolated struct CapoSuggestion: Hashable, Sendable, Identifiable {
    var capo: Int
    /// Average shape difficulty (lower is easier), weighted by how long each chord is held.
    var difficulty: Double
    /// The shapes you actually finger with this capo, each once, in order of appearance.
    var shapes: [Chord]

    var id: Int { capo }
}

nonisolated enum CapoAdvisor {
    /// All capo positions from easiest to hardest.
    static func suggestions(for chart: ChordChart,
                            maxCapo: Int = 7,
                            capoPenalty: Double = 0.15) -> [CapoSuggestion] {
        let totalDuration = chart.entries.reduce(0) { $0 + $1.duration }
        guard totalDuration > 0 else { return [CapoSuggestion(capo: 0, difficulty: 0, shapes: [])] }

        let unique = chart.uniqueChords
        return (0...maxCapo).map { capo in
            let weighted = chart.entries.reduce(0.0) { sum, entry in
                sum + GuitarVoicings.difficulty(of: entry.chord.transposed(by: -capo)) * entry.duration
            }
            return CapoSuggestion(capo: capo,
                                  difficulty: weighted / totalDuration + capoPenalty * Double(capo),
                                  shapes: unique.map { $0.transposed(by: -capo) })
        }
        .sorted { ($0.difficulty, $0.capo) < ($1.difficulty, $1.capo) }
    }

    static func best(for chart: ChordChart) -> CapoSuggestion {
        suggestions(for: chart)[0]
    }
}
