//
//  StrummrTests.swift
//  StrummrTests
//
//  Run with ⌘U in Xcode.
//

import Foundation
import Testing
@testable import Strummr

struct ChordTests {
    @Test func parsesAndPrintsSymbols() throws {
        #expect(try #require(Chord(symbol: "Am7")).symbol() == "Am7")
        #expect(try #require(Chord(symbol: "F/A")).symbol() == "F/A")
        #expect(try #require(Chord(symbol: "Bbmaj7")).symbol(preferFlats: true) == "Bbmaj7")
        #expect(try #require(Chord(symbol: "F#m7b5")).symbol() == "F#m7b5")
        #expect(try #require(Chord(symbol: "Dsus4")).symbol() == "Dsus4")
        #expect(Chord(symbol: "H7") == nil)
    }

    @Test func transposes() throws {
        let c = try #require(Chord(symbol: "C"))
        #expect(c.transposed(by: 3).symbol(preferFlats: true) == "Eb")
        let slash = try #require(Chord(symbol: "Eb/G"))
        #expect(slash.transposed(by: -3).symbol() == "C/E")
    }

    @Test func simplifies() throws {
        #expect(try #require(Chord(symbol: "Fm7")).simplified.symbol() == "Fm")
        #expect(try #require(Chord(symbol: "G7/B")).simplified.symbol() == "G")
    }
}

struct DetectorTests {
    let detector = ChordDetector()

    @Test func namesCommonChords() {
        let cases: [(notes: [String], bass: String, expected: String)] = [
            (["C", "E", "G"], "C", "C"),
            (["A", "C", "E", "G"], "A", "Am7"),   // same notes as C6, but A in the bass
            (["A", "C", "F"], "A", "F/A"),
            (["G", "B", "D", "F"], "G", "G7"),
            (["C", "F", "G"], "C", "Csus4"),
            (["C", "G"], "C", "C"),               // power chord → plain major
            (["C", "E", "G", "B"], "C", "Cmaj7"),
            (["B", "D", "F"], "B", "Bdim"),
        ]
        for testCase in cases {
            let detection = detector.detect(pitchClasses: testCase.notes.compactMap { PitchClass(name: $0) },
                                            bass: PitchClass(name: testCase.bass))
            #expect(detection?.chord.symbol() == testCase.expected,
                    "\(testCase.notes) over \(testCase.bass)")
        }
    }

    @Test func ignoresShortPassingNotes() {
        var chroma = Array(repeating: 0.0, count: 12)
        chroma[0] = 1; chroma[4] = 1; chroma[7] = 1  // C E G
        chroma[2] = 0.1                               // a quick passing D
        #expect(detector.detect(chroma: chroma, bass: PitchClass(0))?.chord.symbol() == "C")
    }
}

struct ParserTests {
    private func score(_ measures: String, divisions: Int = 1) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0">
          <work><work-title>Test</work-title></work>
          <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
          <part id="P1">
            <measure number="1">
              <attributes>
                <divisions>\(divisions)</divisions>
                <key><fifths>0</fifths></key>
                <time><beats>4</beats><beat-type>4</beat-type></time>
              </attributes>
              \(measures)
            </measure>
          </part>
        </score-partwise>
        """.utf8)
    }

    @Test func readsChordsAndBackup() throws {
        let data = score("""
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration></note>
        <note><chord/><pitch><step>E</step><octave>5</octave></pitch><duration>2</duration></note>
        <note><pitch><step>G</step><alter>-1</alter><octave>4</octave></pitch><duration>2</duration></note>
        <backup><duration>4</duration></backup>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration></note>
        """)
        let song = try MusicXMLParser.parse(data: data)
        #expect(song.title == "Test")
        #expect(song.measures.count == 1)
        #expect(song.notes.count == 4)

        let byPitch = Dictionary(uniqueKeysWithValues: song.notes.map { ($0.midi, $0) })
        #expect(byPitch[48]?.start == 0)        // C3 in the left hand, after <backup>
        #expect(byPitch[48]?.duration == 4)
        #expect(byPitch[76]?.start == 0)        // E5 stacked on C5 with <chord/>
        #expect(byPitch[66]?.start == 2)        // Gb4 follows the C5/E5 chord
    }

    @Test func mergesTiedNotes() throws {
        let data = score("""
        <note><pitch><step>A</step><octave>4</octave></pitch><duration>2</duration><tie type="start"/></note>
        <note><pitch><step>A</step><octave>4</octave></pitch><duration>2</duration><tie type="stop"/></note>
        """)
        let song = try MusicXMLParser.parse(data: data)
        #expect(song.notes.count == 1)
        #expect(song.notes.first?.duration == 4)
    }

    @Test func readsPrintedChordSymbols() throws {
        let data = score("""
        <harmony><root><root-step>B</root-step><root-alter>-1</root-alter></root><kind>dominant</kind></harmony>
        <note><pitch><step>B</step><alter>-1</alter><octave>3</octave></pitch><duration>4</duration></note>
        """)
        let song = try MusicXMLParser.parse(data: data)
        #expect(song.writtenChords.count == 1)
        #expect(song.writtenChords.first?.chord.symbol(preferFlats: true) == "Bb7")

        let chart = ChordAnalyzer().analyze(song)
        #expect(chart.source == .writtenInScore)
    }

    @Test func explainsCompressedFiles() {
        #expect(throws: MusicXMLError.compressedFile) {
            try MusicXMLParser.parse(data: Data([0x50, 0x4B, 0x03, 0x04]))
        }
    }
}

struct DemoSongTests {
    @Test func readsDemoSong() throws {
        let song = try SampleSong.load()
        #expect(song.title == "Strummr Demo")
        #expect(song.tempo == 92)
        #expect(song.measures.count == 9)
    }

    @Test func detectsDemoChords() throws {
        let chart = ChordAnalyzer().analyze(try SampleSong.load())
        #expect(chart.key.name == "Ab major")
        #expect(chart.source == .detected)
        let symbols = chart.entries.map { $0.chord.symbol(preferFlats: chart.prefersFlats) }
        #expect(symbols == ["Ab", "Eb", "Fm", "Db", "Ab", "Eb/G", "Fm7", "Db", "Eb7", "Ab"])
    }

    @Test func suggestsCapoOne() throws {
        let chart = ChordAnalyzer().analyze(try SampleSong.load())
        let best = CapoAdvisor.best(for: chart)
        #expect(best.capo == 1)
        #expect(best.shapes.map(\.guitarSymbol) == ["G", "D", "Em", "C", "D/F#", "Em7", "D7"])
    }
}

struct VoicingTests {
    @Test func everyShapePlaysTheRightNotes() {
        for root in 0..<12 {
            for quality in ChordQuality.allCases {
                let chord = Chord(root: PitchClass(root), quality: quality)
                guard let voicing = GuitarVoicings.voicing(for: chord) else { continue }
                let played = Set(voicing.midiNotes.map { PitchClass($0) })
                #expect(played.isSubset(of: Set(chord.pitchClasses)), "\(chord.symbol()) has a wrong note")
                #expect(voicing.midiNotes.min().map { PitchClass($0) } == chord.root,
                        "\(chord.symbol()) should have its root in the bass")
            }
        }
    }

    @Test func commonChordsHaveShapes() throws {
        for name in ["C", "G", "D", "Em", "Am", "F", "Bm", "Bb", "F#m", "Eb7", "C#m7", "Abmaj7"] {
            let chord = try #require(Chord(symbol: name))
            #expect(GuitarVoicings.voicing(for: chord) != nil, "No shape for \(name)")
        }
    }
}
