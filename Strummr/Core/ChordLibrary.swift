//
//  ChordLibrary.swift
//  Strummr
//
//  Every chord Strummr knows (12 roots × 21 chord types) and a forgiving
//  search: "am7", "A minor 7th", "a min7", "Bb", "a# minor", "c sus" all work.
//

import Foundation

nonisolated enum ChordLibrary {
    static let roots: [PitchClass] = (0..<12).map { PitchClass($0) }

    static let all: [Chord] = roots.flatMap { root in
        ChordQuality.allCases.map { Chord(root: root, quality: $0) }
    }

    /// Chords matching the query and filters, best matches first.
    static func search(_ query: String, family: ChordFamily? = nil, root: PitchClass? = nil) -> [Chord] {
        let pool = all.filter { chord in
            (family == nil || chord.quality.family == family) && (root == nil || chord.root == root)
        }
        let needle = normalize(query)
        guard !needle.isEmpty else { return pool }

        var exact: [Chord] = []
        var prefix: [Chord] = []
        var contains: [Chord] = []
        for chord in pool {
            let keys = cachedKeys[chord] ?? searchKeys(for: chord)
            if keys.contains(needle) {
                exact.append(chord)
            } else if keys.contains(where: { $0.hasPrefix(needle) }) {
                prefix.append(chord)
            } else if keys.contains(where: { $0.contains(needle) }) {
                contains.append(chord)
            }
        }
        return exact + prefix + contains
    }

    /// Search keys for every chord, worked out once.
    private static let cachedKeys: [Chord: [String]] = Dictionary(
        uniqueKeysWithValues: all.map { ($0, searchKeys(for: $0)) })

    static func searchKeys(for chord: Chord) -> [String] {
        let sharp = chord.root.name(preferFlats: false)
        let flat = chord.root.name(preferFlats: true)
        return [
            normalize(chord.symbol(preferFlats: false)),
            normalize(chord.symbol(preferFlats: true)),
            normalize(sharp + " " + chord.quality.displayName),
            normalize(flat + " " + chord.quality.displayName),
        ]
    }

    /// Lowercases and folds spoken words into symbol form: "A minor 7th" → "am7".
    static func normalize(_ text: String) -> String {
        var s = " " + text.lowercased() + " "
        let replacements: [(String, String)] = [
            ("♯", "#"), ("♭", "b"),
            (" sharp", "#"), (" flat", "b"),
            ("half diminished", "m7b5"), ("half-diminished", "m7b5"),
            ("diminished", "dim"), ("augmented", "aug"), ("suspended", "sus"),
            ("power chord", "5"), ("power", "5"),
            ("dominant", ""), ("seventh", "7"), ("7th", "7"),
            ("ninth", "9"), ("9th", "9"), ("sixth", "6"), ("6th", "6"),
            ("2nd", "2"), ("4th", "4"),
            ("minor", "m"), ("major", "maj"), ("min", "m"),
        ]
        for (from, to) in replacements {
            s = s.replacingOccurrences(of: from, with: to)
        }
        return s.filter { !$0.isWhitespace && $0 != "-" && $0 != "(" && $0 != ")" }
    }
}
