//
//  LibraryAndSongTests.swift
//  StrummrTests
//

import Foundation
import Testing
@testable import Strummr

struct LibraryTests {
    @Test func everyChordHasAPlayableDiagram() {
        #expect(ChordLibrary.all.count == 12 * ChordQuality.allCases.count)
        for chord in ChordLibrary.all {
            guard let voicing = GuitarVoicings.voicing(for: chord) else {
                Issue.record("No diagram for \(chord.guitarSymbol)")
                continue
            }
            let played = Set(voicing.midiNotes.map { PitchClass($0).value })
            var essential = Set(chord.pitchClasses.map(\.value))
            if chord.quality.intervals.count >= 4, chord.quality.intervals.contains(7) {
                essential.remove(chord.root.transposed(by: 7).value)
            }
            #expect(played.isSubset(of: Set(chord.pitchClasses.map(\.value))), "\(chord.guitarSymbol) has a wrong note")
            #expect(essential.isSubset(of: played), "\(chord.guitarSymbol) is missing a chord tone")
        }
    }

    @Test func parsesExtendedChordNames() {
        let expected: [String: ChordQuality] = [
            "Cadd9": .add9, "G5": .power5, "E7sus4": .sevenSus4, "Am9": .minor9,
            "CmMaj7": .minorMajor7, "Dmaj9": .major9, "A9": .dominant9, "Emadd9": .minorAdd9,
        ]
        for (symbol, quality) in expected {
            #expect(Chord(symbol: symbol)?.quality == quality, "\(symbol)")
            #expect(Chord(symbol: symbol)?.guitarSymbol == symbol)
        }
    }

    @Test func searchUnderstandsSpokenNames() throws {
        #expect(ChordLibrary.search("A minor 7th").first == Chord(symbol: "Am7"))
        #expect(ChordLibrary.search("am7").first == Chord(symbol: "Am7"))
        #expect(ChordLibrary.search("b flat").first == Chord(symbol: "Bb"))
        #expect(ChordLibrary.search("a#").first == Chord(symbol: "Bb"))
        let sus = ChordLibrary.search("c sus").prefix(2).map(\.guitarSymbol)
        #expect(Set(sus) == ["Csus2", "Csus4"])
    }

    @Test func filtersByRootAndType() {
        let minorsInA = ChordLibrary.search("", family: .minor, root: PitchClass(9))
        #expect(minorsInA.map(\.guitarSymbol) == ["Am", "Am6"])
    }

    @Test func detectorIgnoresExtendedChords() {
        // A bare C + G is still read as C, not C5, when analyzing sheet music.
        let detection = ChordDetector().detect(pitchClasses: [PitchClass(0), PitchClass(7)], bass: PitchClass(0))
        #expect(detection?.chord.symbol() == "C")
    }
}

struct UserSongTests {
    private func sampleSong() -> UserSong {
        var song = UserSong(title: "Test Song")
        song.lines = [LyricLine(text: "hello there my friend"), LyricLine(text: "")]
        let first = song.lines[0].id
        let second = song.lines[1].id
        song.place("Em", inLine: first, atWord: 2)
        song.place("G", inLine: first, atWord: 0)
        song.place("C", inLine: second, atWord: 0, beats: 2)
        song.place("D", inLine: second, atWord: 0, beats: 2)
        return song
    }

    @Test func playsChordsInLyricOrder() {
        let song = sampleSong()
        #expect(song.playbackOrder.map(\.symbol) == ["G", "Em", "C", "D"])
        #expect(song.totalBeats == 12)

        let chart = song.chordChart()
        #expect(chart.entries.map(\.start) == [0, 4, 8, 10])
        #expect(chart.entries.map { $0.chord.guitarSymbol } == ["G", "Em", "C", "D"])
        #expect(chart.measures.count == 3)
        #expect(chart.entries(inMeasure: 2).map { $0.chord.guitarSymbol } == ["C", "D"])
    }

    @Test func movesAndRemovesChords() throws {
        var song = sampleSong()
        let em = try #require(song.lines[0].chords.first { $0.symbol == "Em" })
        song.move(em.id, toLine: song.lines[1].id, atWord: 0)
        #expect(song.playbackOrder.map(\.symbol) == ["G", "C", "D", "Em"])

        song.setBeats(8, for: em.id)
        #expect(song.totalBeats == 16)

        song.remove(em.id)
        #expect(song.playbackOrder.map(\.symbol) == ["G", "C", "D"])
    }

    @Test func chordsStayVisibleWhenWordsAreDeleted() {
        var song = sampleSong()
        song.lines[0].text = "hello"   // Em was on word 2, which no longer exists
        let line = song.lines[0]
        #expect(line.orderedChords.map { line.slot(for: $0) } == [0, 1])
    }

    @MainActor
    @Test func storeSavesAndReloads() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("strummr-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = SongStore(fileURL: url)
        var song = store.newSong()
        song.title = "Saved Song"
        song.lines[0].text = "la la la"
        song.place("Am", inLine: song.lines[0].id, atWord: 1)
        store.update(song)

        let reloaded = SongStore(fileURL: url)
        #expect(reloaded.songs.count == 1)
        #expect(reloaded.songs.first?.title == "Saved Song")
        #expect(reloaded.songs.first?.usedSymbols == ["Am"])
    }
}
