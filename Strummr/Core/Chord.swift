//
//  Chord.swift
//  Strummr
//
//  A chord symbol like C, Am7, F/A or Bbmaj7.
//

import Foundation

nonisolated enum ChordFamily: String, CaseIterable, Identifiable, Sendable {
    case major, minor, sevenths, suspended, extended, diminished, power

    var id: String { rawValue }

    var label: String {
        switch self {
        case .major: "Major"
        case .minor: "Minor"
        case .sevenths: "7ths"
        case .suspended: "Sus"
        case .extended: "Add & 9ths"
        case .diminished: "Dim & Aug"
        case .power: "Power"
        }
    }
}

nonisolated enum ChordQuality: String, CaseIterable, Codable, Sendable {
    case major, minor, power5
    case sus2, sus4
    case dominant7, major7, minor7, sevenSus4
    case major6, minor6
    case add9, minorAdd9, dominant9, major9, minor9
    case minorMajor7
    case diminished, augmented, halfDiminished7, diminished7

    /// The chord types the detector considers when reading sheet music. Extended chords
    /// are left out on purpose: a passing note shouldn't turn every C into Cadd9.
    static let detectable: [ChordQuality] = [
        .major, .minor, .diminished, .augmented, .sus2, .sus4,
        .dominant7, .major7, .minor7, .halfDiminished7, .diminished7,
        .major6, .minor6,
    ]

    /// Semitones above the root (14 = the 9th, an octave above the 2nd).
    var intervals: [Int] {
        switch self {
        case .major: [0, 4, 7]
        case .minor: [0, 3, 7]
        case .power5: [0, 7]
        case .sus2: [0, 2, 7]
        case .sus4: [0, 5, 7]
        case .dominant7: [0, 4, 7, 10]
        case .major7: [0, 4, 7, 11]
        case .minor7: [0, 3, 7, 10]
        case .sevenSus4: [0, 5, 7, 10]
        case .major6: [0, 4, 7, 9]
        case .minor6: [0, 3, 7, 9]
        case .add9: [0, 4, 7, 14]
        case .minorAdd9: [0, 3, 7, 14]
        case .dominant9: [0, 4, 7, 10, 14]
        case .major9: [0, 4, 7, 11, 14]
        case .minor9: [0, 3, 7, 10, 14]
        case .minorMajor7: [0, 3, 7, 11]
        case .diminished: [0, 3, 6]
        case .augmented: [0, 4, 8]
        case .halfDiminished7: [0, 3, 6, 10]
        case .diminished7: [0, 3, 6, 9]
        }
    }

    /// Text written after the root: "" for C, "m" for Cm, "maj7" for Cmaj7…
    var suffix: String {
        switch self {
        case .major: ""
        case .minor: "m"
        case .power5: "5"
        case .sus2: "sus2"
        case .sus4: "sus4"
        case .dominant7: "7"
        case .major7: "maj7"
        case .minor7: "m7"
        case .sevenSus4: "7sus4"
        case .major6: "6"
        case .minor6: "m6"
        case .add9: "add9"
        case .minorAdd9: "madd9"
        case .dominant9: "9"
        case .major9: "maj9"
        case .minor9: "m9"
        case .minorMajor7: "mMaj7"
        case .diminished: "dim"
        case .augmented: "aug"
        case .halfDiminished7: "m7b5"
        case .diminished7: "dim7"
        }
    }

    /// Spoken name, used for search ("A minor 7th").
    var displayName: String {
        switch self {
        case .major: "major"
        case .minor: "minor"
        case .power5: "power chord"
        case .sus2: "suspended 2nd"
        case .sus4: "suspended 4th"
        case .dominant7: "7th"
        case .major7: "major 7th"
        case .minor7: "minor 7th"
        case .sevenSus4: "7th suspended 4th"
        case .major6: "6th"
        case .minor6: "minor 6th"
        case .add9: "add 9"
        case .minorAdd9: "minor add 9"
        case .dominant9: "9th"
        case .major9: "major 9th"
        case .minor9: "minor 9th"
        case .minorMajor7: "minor major 7th"
        case .diminished: "diminished"
        case .augmented: "augmented"
        case .halfDiminished7: "half diminished"
        case .diminished7: "diminished 7th"
        }
    }

    var family: ChordFamily {
        switch self {
        case .major, .major6: .major
        case .minor, .minor6: .minor
        case .power5: .power
        case .sus2, .sus4, .sevenSus4: .suspended
        case .dominant7, .major7, .minor7, .minorMajor7: .sevenths
        case .add9, .minorAdd9, .dominant9, .major9, .minor9: .extended
        case .diminished, .augmented, .halfDiminished7, .diminished7: .diminished
        }
    }

    /// Small penalty so the detector prefers simple chords unless the extra note is really there.
    var complexity: Double {
        switch self {
        case .major, .minor: 0.0
        case .dominant7, .major7, .minor7: 0.07
        case .diminished, .augmented, .sus2, .sus4, .halfDiminished7: 0.08
        case .major6, .minor6: 0.09
        case .diminished7: 0.1
        case .power5, .sevenSus4, .add9, .minorAdd9, .minorMajor7: 0.1
        case .dominant9, .major9, .minor9: 0.12
        }
    }

    /// Beginner-friendly version: extensions dropped, back to a plain triad.
    var simplified: ChordQuality {
        switch self {
        case .dominant7, .major7, .major6, .augmented, .add9, .dominant9, .major9, .power5: .major
        case .minor7, .minor6, .minorAdd9, .minor9, .minorMajor7: .minor
        case .halfDiminished7, .diminished7: .diminished
        case .sevenSus4: .sus4
        default: self
        }
    }

    static let bySuffix: [String: ChordQuality] = {
        var table: [String: ChordQuality] = [:]
        for quality in ChordQuality.allCases { table[quality.suffix] = quality }
        // Common alternate spellings.
        table["min"] = .minor
        table["maj"] = .major
        table["M7"] = .major7
        table["min7"] = .minor7
        table["ø"] = .halfDiminished7
        table["ø7"] = .halfDiminished7
        table["°"] = .diminished
        table["°7"] = .diminished7
        table["+"] = .augmented
        table["2"] = .add9
        table["m(maj7)"] = .minorMajor7
        table["mmaj7"] = .minorMajor7
        table["sus"] = .sus4
        return table
    }()
}

nonisolated struct Chord: Hashable, Codable, Sendable {
    var root: PitchClass
    var quality: ChordQuality
    /// Bass note for slash chords (F/A). Nil when the root is in the bass.
    var bass: PitchClass?

    init(root: PitchClass, quality: ChordQuality, bass: PitchClass? = nil) {
        self.root = root
        self.quality = quality
        self.bass = (bass == root) ? nil : bass
    }

    var pitchClasses: [PitchClass] {
        quality.intervals.map { root.transposed(by: $0) }
    }

    func symbol(preferFlats: Bool = false) -> String {
        var text = root.name(preferFlats: preferFlats) + quality.suffix
        if let bass { text += "/" + bass.name(preferFlats: preferFlats) }
        return text
    }

    /// Name using guitar conventions (Bb, Eb, F#) — used for chord shapes and the library.
    var guitarSymbol: String {
        var text = root.guitarName + quality.suffix
        if let bass { text += "/" + bass.guitarName }
        return text
    }

    /// "A minor 7th", "Bb major".
    var spokenName: String {
        root.guitarName + " " + quality.displayName
    }

    func transposed(by semitones: Int) -> Chord {
        Chord(root: root.transposed(by: semitones),
              quality: quality,
              bass: bass?.transposed(by: semitones))
    }

    /// Drops the slash bass and extensions: Fm7/Eb → Fm.
    var simplified: Chord {
        Chord(root: root, quality: quality.simplified)
    }

    /// Parses symbols like "C", "Am7", "F/A", "Bbmaj7", "F#m7b5", "Cadd9".
    init?(symbol: String) {
        let trimmed = symbol.trimmingCharacters(in: .whitespaces)
        let pieces = trimmed.split(separator: "/", maxSplits: 1).map(String.init)
        guard let main = pieces.first, let letter = main.first else { return nil }

        var rootText = String(letter)
        var rest = main.dropFirst()
        if let accidental = rest.first, "#♯b♭".contains(accidental) {
            rootText.append(accidental)
            rest = rest.dropFirst()
        }
        guard let root = PitchClass(name: rootText),
              let quality = ChordQuality.bySuffix[String(rest)] else { return nil }

        var bass: PitchClass? = nil
        if pieces.count == 2 {
            guard let parsedBass = PitchClass(name: pieces[1]) else { return nil }
            bass = parsedBass
        }
        self.init(root: root, quality: quality, bass: bass)
    }
}
