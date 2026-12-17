//
//  Song.swift
//  Strummr
//
//  The note-level contents of an imported score.
//  All times are measured in quarter notes from the start of the song.
//

import Foundation

nonisolated struct Note: Hashable, Codable, Sendable {
    /// MIDI note number (middle C = 60).
    var midi: Int
    var start: Double
    var duration: Double

    var end: Double { start + duration }
    var pitchClass: PitchClass { PitchClass(midi) }
}

nonisolated struct Measure: Hashable, Codable, Sendable {
    /// Position in the score, starting at 0.
    var index: Int
    var start: Double
    var length: Double
    var beats: Int
    var beatType: Int

    var end: Double { start + length }
    /// Length of one beat in quarter notes (1 in 4/4, 0.5 in 6/8).
    var beatLength: Double { 4.0 / Double(beatType) }
}

/// A chord symbol printed in the score itself (MusicXML <harmony>).
nonisolated struct WrittenChord: Hashable, Codable, Sendable {
    var start: Double
    var chord: Chord
}

nonisolated struct Song: Codable, Sendable {
    var title: String
    var composer: String?
    /// Quarter-note beats per minute.
    var tempo: Double
    /// Key signature from the score: number of sharps (positive) or flats (negative).
    var keyFifths: Int?
    /// "major" or "minor" if the score says so.
    var keyMode: String?
    var measures: [Measure]
    var notes: [Note]
    var writtenChords: [WrittenChord]

    var length: Double { measures.last?.end ?? notes.map(\.end).max() ?? 0 }

    func measureIndex(at time: Double) -> Int {
        // Last measure that starts at or before `time`.
        var result = 0
        for measure in measures where measure.start <= time + 1e-9 {
            result = measure.index
        }
        return result
    }
}
