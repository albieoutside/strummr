//
//  SongWritingTests.swift
//  StrummrTests
//
//  Song builder: chords between words, moving and inserting lines, and chord ideas.
//

import Foundation
import Testing
@testable import Strummr

struct SongWritingTests {
    private func symbols(_ suggestion: ChordSuggestion) -> [String] { suggestion.symbols }

    // MARK: Chords between words

    @Test func chordsBetweenWordsPlayInOrder() throws {
        var song = UserSong()
        let lineID = try #require(song.lines.first?.id)
        song.lines[0].text = "hello big world"
        song.place("A", inLine: lineID, atWord: 2)                       // on "world"
        song.place("B", inLine: lineID, atWord: 1, betweenWords: true)   // between "hello" and "big"
        song.place("C", inLine: lineID, atWord: 1)                       // on "big"
        #expect(song.playbackOrder.map(\.symbol) == ["B", "C", "A"])
        #expect(song.lines[0].chords(at: 1, betweenWords: true).map(\.symbol) == ["B"])
        #expect(song.lines[0].chords(at: 1, betweenWords: false).map(\.symbol) == ["C"])

        // Moving a chord into a gap.
        let a = try #require(song.playbackOrder.last?.id)
        song.move(a, toLine: lineID, atWord: 2, betweenWords: true)
        #expect(song.playbackOrder.map(\.symbol) == ["B", "C", "A"])
        #expect(song.lines[0].chords(at: 2, betweenWords: true).map(\.symbol) == ["A"])
    }

    @Test func suggestionsGoRightAfterTheirChord() throws {
        var song = UserSong()
        let lineID = try #require(song.lines.first?.id)
        song.lines[0].text = "one two three"
        song.place("Am", inLine: lineID, atWord: 0)
        let anchor = try #require(song.place("F", inLine: lineID, atWord: 1))
        song.place("G", inLine: lineID, atWord: 2)
        let added = song.insert(["C", "E"], after: anchor)
        #expect(added.count == 2)
        #expect(song.playbackOrder.map(\.symbol) == ["Am", "F", "C", "E", "G"])
    }

    @Test func openingChordsSpreadAlongTheLine() throws {
        var song = UserSong()
        let lineID = try #require(song.lines.first?.id)
        song.lines[0].text = "a b c d e f g h"
        song.fill(["Am", "F", "C", "G"], inLine: lineID)
        #expect(song.lines[0].chords.map(\.wordIndex) == [0, 2, 4, 6])
    }

    @Test func oldChordsLoadWithoutGapsOrPatterns() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","symbol":"Am","wordIndex":2}"#
        let placed = try JSONDecoder().decode(PlacedChord.self, from: Data(json.utf8))
        #expect(placed.betweenWords == false)
        #expect(placed.beats == 4)
        #expect(placed.patternName == nil)
        #expect(placed.offsetSixteenths == 0)
        let roundTrip = try JSONDecoder().decode(PlacedChord.self, from: JSONEncoder().encode(placed))
        #expect(roundTrip == placed)
    }

    // MARK: Pushes

    private func fourChords() -> UserSong {
        var song = UserSong()
        song.lines = [LyricLine(text: "", chords: ["G", "C", "D", "Em"].map { PlacedChord(symbol: $0, wordIndex: 0) })]
        return song
    }

    @Test func pushedChordsComeInEarly() throws {
        var song = fourChords()
        let c = song.lines[0].chords[1].id
        let d = song.lines[0].chords[2].id
        #expect(song.canSetOffset(-2, for: c))
        song.setOffset(-2, for: c)     // C pushed ½ beat, onto the "&" of 4 in bar 1
        song.setOffset(2, for: d)      // D half a beat late, on the "&" of 1 in bar 3

        let chart = song.chordChart()
        #expect(chart.entries.map(\.start) == [0, 3.5, 8.5, 12])
        #expect(chart.entries.map(\.duration) == [3.5, 5, 3.5, 4])

        let events = SongRenderer().strumEvents(chart: chart, plan: StrumPlan(.oldFaithful))
        // Old Faithful has an up strum on the "&" of 4, so the pushed C rides it.
        let push = try #require(events.first { $0.quarter == 3.5 })
        #expect(push.chord.guitarSymbol == "C")
        #expect(push.direction == .up)
        #expect(!push.isAddedForChordChange)
        // It rests on the "&" of 1, so a strum is added there for the late D.
        let late = try #require(events.first { $0.quarter == 8.5 })
        #expect(late.chord.guitarSymbol == "D")
        #expect(late.direction == .down)
        #expect(late.isAddedForChordChange)
    }

    @Test func pushesStayInsideTheSong() throws {
        var song = fourChords()
        let first = song.lines[0].chords[0].id
        let second = song.lines[0].chords[1].id
        #expect(!song.canSetOffset(-2, for: first))          // the first chord always starts the song
        #expect(song.canSetOffset(-8, for: second))          // 2 beats early fits after a 4-beat G
        song.setBeats(1, for: first)                           // G is now only one beat long…
        #expect(!song.canSetOffset(-4, for: second))         // …so C can't come in a whole beat early
        #expect(song.canSetOffset(-2, for: second))
    }

    @Test func pushAWholeLine() {
        var song = fourChords()
        let lineID = song.lines[0].id
        song.setOffsets(-2, inLine: lineID)
        #expect(song.lines[0].chords.map(\.offsetSixteenths) == [0, -2, -2, -2])
        #expect(song.chordChart().entries.map(\.start) == [0, 3.5, 7.5, 11.5])
        song.setOffsets(0, inLine: lineID)
        #expect(song.lines[0].chords.allSatisfy { $0.offsetSixteenths == 0 })
    }

    @Test func moreWaysToComeInEarly() throws {
        var song = fourChords()
        let c = song.lines[0].chords[1].id
        song.setOffset(-6, for: c)                               // 1½ beats early: the "&" of 2
        #expect(song.chordChart().entries.map(\.start) == [0, 2.5, 8, 12])

        // A quarter-beat push lands on the "a" of 4 when the strumming is in 16ths.
        song.setOffset(-1, for: c)
        let chart = song.chordChart()
        #expect(chart.entries[1].start == 3.75)
        let events = SongRenderer().strumEvents(chart: chart, plan: StrumPlan(.funk16))
        let push = try #require(events.first { $0.quarter == 3.75 })
        #expect(push.chord.guitarSymbol == "C")
    }

    @Test func timingNames() {
        #expect(UserSong.timingName(0) == "on the beat")
        #expect(UserSong.timingName(-2) == "pushed ½ beat early")
        #expect(UserSong.timingName(-1) == "¼ beat early")
        #expect(UserSong.timingName(-4) == "1 beat early")
        #expect(UserSong.timingName(-6) == "1½ beats early")
        #expect(UserSong.timingName(-8) == "2 beats early")
        #expect(UserSong.timingName(2) == "½ beat late")
        #expect(ChordBand.shortName(-6) == "−1½")
        #expect(ChordBand.shortName(1) == "+¼")
        #expect(UserSong.timingChoices.filter { $0.offset < 0 }.count == 6)
    }

    @Test func version19TimingStillLoads() throws {
        // v19 saved pushes in eighth notes.
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","symbol":"C","wordIndex":0,"beats":4,"offsetEighths":-1}"#
        let placed = try JSONDecoder().decode(PlacedChord.self, from: Data(json.utf8))
        #expect(placed.offsetSixteenths == -2)
        let saved = String(decoding: try JSONEncoder().encode(placed), as: UTF8.self)
        #expect(saved.contains("offsetSixteenths"))
        #expect(!saved.contains("offsetEighths"))
    }

    // MARK: Lines

    @Test func linesMoveAndInsert() {
        var song = UserSong()
        song.lines = ["one", "two", "three"].map { LyricLine(text: $0) }
        let ids = song.lines.map(\.id)

        song.moveLine(ids[2], by: -1)
        #expect(song.lines.map(\.text) == ["one", "three", "two"])
        song.moveLine(ids[0], by: -1)                                   // already at the top
        #expect(song.lines.map(\.text) == ["one", "three", "two"])

        song.moveLine(ids[1], before: ids[0])                           // drag "two" above "one"
        #expect(song.lines.map(\.text) == ["two", "one", "three"])

        let new = song.insertLine(at: 1)                                // the forgotten line
        #expect(song.lines.map(\.id)[1] == new)
        #expect(song.lines.count == 4)
    }

    // MARK: Copy, paste, slide

    @Test func linesBecomeChordSheetText() throws {
        var song = UserSong()
        let lineID = try #require(song.lines.first?.id)
        song.lines[0].text = "hello big world"
        song.place("A", inLine: lineID, atWord: 2)
        song.place("B", inLine: lineID, atWord: 1, betweenWords: true)
        song.place("C", inLine: lineID, atWord: 1)
        let text = ChordProText.text(for: song.lines[0])
        #expect(text == "hello [B] [C]big [A]world")

        // …and back again.
        let parsed = ChordProText.line(from: text)
        #expect(parsed.text == "hello big world")
        #expect(parsed.orderedChords.map(\.symbol) == ["B", "C", "A"])
        #expect(parsed.chords(at: 1, betweenWords: true).map(\.symbol) == ["B"])
        #expect(parsed.chords(at: 2, betweenWords: false).map(\.symbol) == ["A"])
    }

    @Test func pastingChordSheetsFromOtherApps() {
        let sheet = """
        {title: Test}
        [Chorus]
        [G]Strumming on a [Em]summer night
        beau[C]tiful [D]
        [Am] [F]

        """
        let lines = ChordProText.lines(from: sheet)
        #expect(lines.map(\.text) == ["[Chorus]", "Strumming on a summer night", "beautiful", ""])
        #expect(lines[1].orderedChords.map(\.symbol) == ["G", "Em"])
        #expect(lines[1].orderedChords.map(\.wordIndex) == [0, 3])
        #expect(lines[2].orderedChords.map(\.symbol) == ["C", "D"])
        #expect(lines[2].chords(at: 1, betweenWords: false).map(\.symbol) == ["D"])   // end of the line
        #expect(lines[3].orderedChords.map(\.symbol) == ["Am", "F"])                  // instrumental line
        #expect(ChordProText.lines(from: "just words\nmore words").allSatisfy { $0.chords.isEmpty })
    }

    @Test func chordsAboveLyricsSheetsImport() {
        let sheet = ChordProText.sheet(from: """
        Title: Not a Little
        Tempo: 70 BPM

        Verse 1
        Dmaj7                    Bm7
        I was never good at half a glass,
        Em7                          A7sus4  A
        never left the last bite on the plate,

        Bridge
        D                        A              Gm (let it ring)
        but your name's like honey on the back of my tongue.
        G – Gm – D
        """)
        #expect(sheet.title == "Not a Little")
        #expect(sheet.tempo == 70)
        #expect(sheet.lines.map(\.text) == ["Verse 1",
                                             "I was never good at half a glass,",
                                             "never left the last bite on the plate,",
                                             "Bridge",
                                             "but your name's like honey on the back of my tongue.",
                                             ""])
        let first = sheet.lines[1]
        #expect(first.orderedChords.map(\.symbol) == ["Dmaj7", "Bm7"])
        #expect(first.orderedChords.map(\.wordIndex) == [0, 6])           // "I", "a"
        #expect(first.orderedChords.map(\.beats) == [4, 4])
        let second = sheet.lines[2]
        #expect(second.orderedChords.map(\.symbol) == ["Em7", "A7sus4", "A"])
        #expect(second.orderedChords.map(\.beats) == [4, 2, 2])          // A7sus4 → A share a bar
        #expect(sheet.lines[4].orderedChords.map(\.symbol) == ["D", "A", "Gm"])   // "(let it ring)" = one strum
        #expect(sheet.lines[5].orderedChords.map(\.symbol) == ["G", "Gm", "D"])   // chords on their own line
    }

    @Test func pastedLinesAreNewCopies() {
        var song = UserSong()
        song.lines = [LyricLine(text: "verse", chords: [PlacedChord(symbol: "G", wordIndex: 0, offsetSixteenths: -2)]),
                      LyricLine(text: "chorus")]
        let copied = song.lines(withIDs: [song.lines[0].id])
        let pasted = song.insertCopies(of: copied, at: 2)
        #expect(song.lines.map(\.text) == ["verse", "chorus", "verse"])
        #expect(pasted.first != song.lines[0].id)
        #expect(song.lines[2].chords.first?.id != song.lines[0].chords.first?.id)
        #expect(song.lines[2].chords.first?.offsetSixteenths == -2)        // timing comes along

        song.moveLine(from: 2, to: 0)                                       // hold and slide to the top
        #expect(song.lines.map(\.text) == ["verse", "verse", "chorus"])

        song.removeLines(Set(song.lines.map(\.id)))
        #expect(song.lines.count == 1)                                     // a song always keeps one line
    }

    // MARK: Chord ideas

    @Test func sadIdeasAfterAMinor() {
        let key = MusicalKey(tonic: PitchClass(9), isMinor: true)
        let am = Chord(root: PitchClass(9), quality: .minor)
        let ideas = ChordSuggester.suggestions(after: am, in: key, mood: .sad)
        #expect(ideas.first.map(symbols) == ["AmMaj7", "Am7", "Am6"])          // line cliché
        #expect(ideas.contains { symbols($0) == ["F"] })                        // vi → IV
        #expect(ideas.count <= 4)
    }

    @Test func happyIdeasAfterG() {
        let key = MusicalKey(tonic: PitchClass(7), isMinor: false)
        let g = Chord(root: PitchClass(7), quality: .major)
        let ideas = ChordSuggester.suggestions(after: g, in: key, mood: .happy).map(symbols)
        #expect(ideas.contains(["C"]))
        #expect(ideas.contains(["D"]))
        #expect(ideas.contains(["Em", "C", "D"]))
    }

    @Test func minorFourInSadSongs() {
        let key = MusicalKey(tonic: PitchClass(0), isMinor: false)
        let f = Chord(root: PitchClass(5), quality: .major)
        let ideas = ChordSuggester.suggestions(after: f, in: key, mood: .sad).map(symbols)
        #expect(ideas.contains(["Fm"]))
    }

    @Test func flatKeysAreSpelledWithFlats() {
        let key = MusicalKey(tonic: PitchClass(5), isMinor: false)      // F major
        let f = Chord(root: PitchClass(5), quality: .major)
        let ideas = ChordSuggester.suggestions(after: f, in: key, mood: .happy).flatMap(symbols)
        #expect(ideas.contains("Bb"))
        #expect(!ideas.contains("A#"))
    }

    @Test func findsTheKey() {
        func chords(_ symbols: [String]) -> [(chord: Chord, beats: Int)] {
            symbols.compactMap { Chord(symbol: $0) }.map { ($0, 4) }
        }
        #expect(ChordSuggester.key(for: chords(["G", "C", "D", "Em"])) == MusicalKey(tonic: PitchClass(7), isMinor: false))
        #expect(ChordSuggester.key(for: chords(["Am"])) == MusicalKey(tonic: PitchClass(9), isMinor: true))
        #expect(ChordSuggester.key(for: chords(["Am", "F", "C", "G", "Am"])).tonic.value == 9)
    }

    /// Every idea, from every chord in every key and mood, must be a real chord the app can play.
    @Test func everyIdeaIsPlayable() {
        let qualities: [ChordQuality] = [.major, .minor, .dominant7, .major7, .minor7, .diminished]
        for mood in SongMood.allCases {
            for opener in ChordSuggester.openingIdeas(for: mood) {
                #expect((2...4).contains(opener.chords.count))
                #expect(opener.symbols.allSatisfy { Chord(symbol: $0) != nil }, "\(opener.label)")
            }
            for tonic in 0..<12 {
                for isMinor in [false, true] {
                    let key = MusicalKey(tonic: PitchClass(tonic), isMinor: isMinor)
                    for root in 0..<12 {
                        for quality in qualities {
                            let chord = Chord(root: PitchClass(root), quality: quality)
                            let ideas = ChordSuggester.suggestions(after: chord, in: key, mood: mood)
                            #expect(!ideas.isEmpty || quality == .diminished, "\(chord.guitarSymbol) \(mood)")
                            for idea in ideas {
                                #expect(idea.symbols.allSatisfy { Chord(symbol: $0) == idea.chords[idea.symbols.firstIndex(of: $0)!] },
                                        "\(idea.label)")
                            }
                        }
                    }
                }
            }
        }
    }
}
