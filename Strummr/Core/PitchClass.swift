//
//  PitchClass.swift
//  Strummr
//
//  One of the 12 note names, ignoring octave.
//  C = 0, C#/Db = 1, D = 2 … B = 11.
//

import Foundation

nonisolated struct PitchClass: Hashable, Codable, Comparable, Sendable {
    let value: Int

    init(_ value: Int) {
        self.value = ((value % 12) + 12) % 12
    }

    static let sharpNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    static let flatNames = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]
    /// How guitarists usually name chord shapes (Bb, Eb, F#…), regardless of key.
    static let guitarNames = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

    func name(preferFlats: Bool) -> String {
        preferFlats ? Self.flatNames[value] : Self.sharpNames[value]
    }

    var guitarName: String { Self.guitarNames[value] }

    func transposed(by semitones: Int) -> PitchClass {
        PitchClass(value + semitones)
    }

    static func < (lhs: PitchClass, rhs: PitchClass) -> Bool {
        lhs.value < rhs.value
    }

    /// MusicXML spells notes as a step letter plus an alteration (-1 = flat, 1 = sharp).
    init?(step: String, alter: Int = 0) {
        let steps: [String: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        guard let base = steps[step.uppercased()] else { return nil }
        self.init(base + alter)
    }

    /// Parses names like "C", "F#", "Bb", "Eb", "C♯", "B♭".
    init?(name: String) {
        guard let first = name.first else { return nil }
        var alter = 0
        for ch in name.dropFirst() {
            switch ch {
            case "#", "♯": alter += 1
            case "b", "♭": alter -= 1
            default: return nil
            }
        }
        self.init(step: String(first), alter: alter)
    }
}
