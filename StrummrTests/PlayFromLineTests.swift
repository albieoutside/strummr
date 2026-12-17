//
//  PlayFromLineTests.swift
//  StrummrTests
//
//  Starting playback from any line, not just the top of the song.
//

import Foundation
import Testing
@testable import Strummr

struct PlayFromLineTests {
    private func line(_ text: String, _ chords: [(String, Int)]) -> LyricLine {
        LyricLine(text: text, chords: chords.enumerated().map { PlacedChord(symbol: $1.0, wordIndex: $0, beats: $1.1) })
    }

    @Test func linesStartWhereTheirFirstChordDoes() {
        var song = UserSong()
        song.lines = [line("one two", [("G", 4), ("C", 4)]),
                      LyricLine(text: "Chorus"),
                      line("three four", [("D", 2), ("Em", 2)])]
        #expect(song.startQuarter(ofLine: song.lines[0].id) == 0)
        #expect(song.startQuarter(ofLine: song.lines[1].id) == 8)     // a heading starts at the next chord
        #expect(song.startQuarter(ofLine: song.lines[2].id) == 8)
        #expect(song.startQuarter(ofLine: UUID()) == nil)
    }

    @Test func pushedChordsStartEarly() {
        var song = UserSong()
        song.lines = [line("one", [("G", 4)]), line("two", [("C", 4)])]
        song.lines[1].chords[0].offsetSixteenths = -2                   // half a beat early
        #expect(song.startQuarter(ofLine: song.lines[1].id) == 3.5)
    }

    @Test func playbackStartsAtTheLine() throws {
        var song = UserSong()
        song.lines = [line("one two", [("G", 4), ("C", 4)]), line("three four", [("D", 4), ("Em", 4)])]
        let start = try #require(song.startQuarter(ofLine: song.lines[1].id))
        let prepared = SongRenderer().prepare(chart: song.chordChart(), capo: 0,
                                              plan: StrumPlan(.oldFaithful), bpm: 120,
                                              fromQuarter: start, countIn: false)
        let first = try #require(prepared.strums.first)
        #expect(abs(first.time) < 0.05)
        #expect(first.chord == Chord(symbol: "D"))
        #expect(prepared.events.allSatisfy { $0.quarter >= start - 1e-9 })
        #expect(abs(prepared.duration - (4.0 + SongRenderer().ringOut)) < 0.01)   // two bars at 120 BPM, then ring-out
    }

    @Test func playbackCanStartMidBar() throws {
        var song = UserSong()
        song.lines = [line("one", [("G", 2)]), line("two three", [("C", 2), ("D", 4)])]
        let start = try #require(song.startQuarter(ofLine: song.lines[1].id))
        #expect(start == 2)
        let prepared = SongRenderer().prepare(chart: song.chordChart(), capo: 0,
                                              plan: StrumPlan(.wholeNotes), bpm: 120,
                                              fromQuarter: start, countIn: false)
        // One strum a bar, but the line's first chord still sounds right away.
        let first = try #require(prepared.strums.first)
        #expect(abs(first.time) < 0.05)
        #expect(first.chord == Chord(symbol: "C"))
    }
}
