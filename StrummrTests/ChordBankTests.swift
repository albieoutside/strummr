//
//  ChordBankTests.swift
//  StrummrTests
//
//  The chord bank's ideas, swaps and key changes (v27).
//

import Foundation
import Testing
@testable import Strummr

struct ChordBankTests {
    private func song(_ symbols: [String]) -> UserSong {
        var song = UserSong()
        song.lines = [LyricLine(text: "one two three four",
                                chords: symbols.enumerated().map { PlacedChord(symbol: $1, wordIndex: $0) })]
        return song
    }

    @Test func countsEachChord() {
        let song = song(["G", "C", "G", PlacedChord.restSymbol, "D"])
        #expect(song.chordCounts == ["G": 2, "C": 1, "D": 1])
    }

    @Test func swapsEverywhereOrJustOne() {
        var song = song(["C", "G", "C"])
        #expect(song.replaceChord("C", with: "Cadd9") == 2)
        #expect(song.playbackOrder.map(\.symbol) == ["Cadd9", "G", "Cadd9"])

        var one = self.song(["C", "G", "C"])
        let last = one.playbackOrder[2].id
        #expect(one.replaceChord("C", with: "Am", only: [last]) == 1)
        #expect(one.playbackOrder.map(\.symbol) == ["C", "G", "Am"])
    }

    @Test func movesTheSongToAnotherKey() {
        var song = song(["G", "Em", "C", PlacedChord.restSymbol, "D/F#"])
        song.transposeChords(by: 2)
        #expect(song.playbackOrder.map(\.symbol) == ["A", "F#m", "D", PlacedChord.restSymbol, "E/G#"])
        song.transposeChords(by: -2)
        #expect(song.playbackOrder.map(\.symbol) == ["G", "Em", "C", PlacedChord.restSymbol, "D/F#"])
    }

    @Test func ideasForAMajorChord() throws {
        let ideas = ChordVariations.ideas(for: try #require(Chord(symbol: "C")), limit: 20).map(\.symbol)
        #expect(ideas.contains("Cmaj7"))
        #expect(ideas.contains("Cadd9"))
        #expect(ideas.contains("Cm"))          // same root, sadder
        #expect(ideas.contains("Am"))          // relative minor
        #expect(ideas.contains("C/E"))         // smoother bass
        #expect(!ideas.contains("C"))          // not itself
    }

    @Test func ideasForAMinorChord() throws {
        let ideas = ChordVariations.ideas(for: try #require(Chord(symbol: "Em")), limit: 20).map(\.symbol)
        #expect(ideas.contains("Em7"))
        #expect(ideas.contains("E"))           // same root, brighter
        #expect(ideas.contains("G"))           // relative major
        #expect(!ideas.contains("Em"))
    }

    @Test func slashChordsCanLoseTheirBass() throws {
        let ideas = ChordVariations.ideas(for: try #require(Chord(symbol: "D/F#")))
        #expect(ideas.first?.symbol == "D")
    }

    @Test func everyIdeaHasAShape() throws {
        for symbol in ["G", "C", "D", "Em", "Am", "B7", "F", "Bm", "Cadd9", "Dsus4"] {
            for idea in ChordVariations.ideas(for: try #require(Chord(symbol: symbol))) {
                #expect(GuitarVoicings.voicing(for: idea.chord) != nil, "\(idea.symbol)")
                #expect(Chord(symbol: idea.symbol) == idea.chord, "\(idea.symbol) should read back")
            }
        }
    }
}

struct SixthChordTests {
    @Test func openSixthChords() throws {
        #expect(GuitarVoicings.voicing(for: try #require(Chord(symbol: "G6")))?.frets == [3, 2, 0, 0, 0, 0])
        #expect(GuitarVoicings.voicing(for: try #require(Chord(symbol: "C6")))?.frets == [nil, 3, 2, 2, 1, 0])
        #expect(GuitarVoicings.voicing(for: try #require(Chord(symbol: "E6")))?.frets == [0, 2, 2, 1, 2, 0])
    }

    @Test func sixthChordsStayLowOnTheNeck() throws {
        // Root on the low E string now, not a barre at the 8th to 10th fret.
        let f6 = try #require(GuitarVoicings.voicing(for: try #require(Chord(symbol: "F6"))))
        #expect(f6.barre == 1)
        let gm6 = try #require(GuitarVoicings.voicing(for: try #require(Chord(symbol: "Gm6"))))
        #expect(gm6.barre == 3)
    }
}
