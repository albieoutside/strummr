//
//  PlayAlongTests.swift
//  StrummrTests
//
//  The play-along screen's view of a song: chords in order, on their lines.
//

import Foundation
import Testing
@testable import Strummr

struct PlayAlongTests {
    @Test func songChordsBecomeCuesInPlayingOrder() {
        var song = UserSong()
        song.lines = [LyricLine(text: "Verse"),
                      LyricLine(text: "one two three",
                                chords: [PlacedChord(symbol: "G", wordIndex: 0),
                                         PlacedChord(symbol: PlacedChord.restSymbol, wordIndex: 1, beats: 1),
                                         PlacedChord(symbol: "Em(maj7)", wordIndex: 2)]),
                      LyricLine(text: "four", chords: [PlacedChord(symbol: "C", wordIndex: 1)])]
        let sheet = PlayAlongSheet(song: song, plan: StrumPlan(.oldFaithful))

        // Stops have no chart entry, so they aren't chords to play.
        #expect(sheet.cues.map(\.symbol) == ["G", "Em(maj7)", "C"])
        #expect(sheet.cues.map(\.id) == [0, 2, 3])               // = chart entry IDs
        #expect(sheet.chart.entries.map(\.id) == [0, 2, 3])
        #expect(sheet.cues.map(\.row) == [1, 1, 2])

        #expect(sheet.rows.count == 3)
        #expect(sheet.rows[0].isHeading)
        #expect(sheet.rows[0].start == 0)                         // a heading plays from the next chord
        #expect(sheet.rows[1].slots.map(\.wordIndex) == [0, 2])
        #expect(sheet.rows[2].slots.first?.wordIndex == 1)        // end of the line
        #expect(sheet.rows[2].start == 9)                         // 4 + 1 + 4 beats in
    }

    @Test func chartsGetARowEveryTwoBars() {
        var song = UserSong()
        song.lines = [LyricLine(text: "", chords: ["G", "C", "D", "Em", "G"].enumerated().map {
            PlacedChord(symbol: $1, wordIndex: $0)
        })]
        let chart = song.chordChart()
        let sheet = PlayAlongSheet(title: "Test", chart: chart, plan: StrumPlan(.oldFaithful), bpm: 90, capo: 2)
        #expect(sheet.rows.count == 3)
        #expect(sheet.rows.map { $0.slots.count } == [2, 2, 1])
        #expect(sheet.rows.map(\.start) == [0, 8, 16])
        #expect(!sheet.hasLyrics)
        #expect(sheet.capo == 2)
    }
}
