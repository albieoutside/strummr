//
//  ChordProExtensionsTests.swift
//  StrummrTests
//
//  ChordPro sections and Strummr's {x_strummr_…} directives (v26), using parts of
//  Al's "Love Write".
//

import Foundation
import Testing
@testable import Strummr

struct ChordProExtensionsTests {
    static let loveWrite = """
    {title: Love Write}
    {artist: Al Gonzales}
    {key: Em}
    {tempo: 70}
    {time: 4/4}

    # Strummr extensions (other ChordPro apps ignore x_ directives)
    {define: Em base-fret 1 frets 0 2 2 0 0 0}

    {start_of_verse: Verse 1}
    {x_strummr_style: fingerpick}
    {x_strummr_pattern: T:root i:G m:B i:G T:D i:G m:B i:G}
    {x_strummr_chords_per_bar: 1}
    {x_strummr_dynamics: soft}
    {x_strummr_feel: normal}
    [Em]Starved for a touch that I [Em(maj7)]never had,
    [Am]watched you flinch and [B7]look away.
    {end_of_verse}

    {start_of_verse: Pre-chorus 1}
    {x_strummr_style: strum}
    {x_strummr_pattern: D - D U - U D U}
    {x_strummr_chords_per_bar: 2}
    {x_strummr_dynamics: soft}
    [Am]Mama said too much will [Am(maj7)]make you sick,
    {x_strummr_hold: B7}
    With this mouth I [B7]have
    {end_of_verse}

    {start_of_chorus: Chorus}
    {x_strummr_style: strum}
    {x_strummr_pattern: D - D U - U D U}
    {x_strummr_chords_per_bar: 2}
    {x_strummr_dynamics: full}
    [G]So I'll learn, to [Gmaj7]love you slow,
    {x_strummr_soft_chord: Cm}
    [Cm]I'm sorry if I [G/B]loved you too [Em]loud,
    {end_of_chorus}

    {start_of_bridge: Bridge}
    {x_strummr_style: strum}
    {x_strummr_pattern: D - - - D - - -}
    {x_strummr_chords_per_bar: 2}
    {x_strummr_dynamics: quietest}
    {x_strummr_feel: half-time}
    [Em]So I'll learn, to [Em(maj7)]love you slow,
    {x_strummr_hold: D}
    {x_strummr_fade_after: true}
    [G/B]My heart can't help it [Am7]until I know [D]how.
    {end_of_bridge}

    {start_of_chorus: Final Chorus}
    {x_strummr_style: strum}
    {x_strummr_pattern: D - D U - U D U}
    {x_strummr_chords_per_bar: 2}
    {x_strummr_dynamics: loudest}
    {x_strummr_feel: normal}
    [Am7]My heart can't help it until I [D]know [G]how.
    {x_strummr_ritardando: true}
    [Am7]My heart can't help it until I [D]know [Em]how.
    {x_strummr_ritardando: true}
    {x_strummr_single_strums: true}
    [C]My heart can't help it until I [Cm]know [G]how.
    {end_of_chorus}
    """

    private var sheet: ChordProText.Sheet { ChordProText.sheet(from: Self.loveWrite) }

    private func line(_ text: String, in sheet: ChordProText.Sheet) throws -> LyricLine {
        try #require(sheet.lines.first { $0.text.hasPrefix(text) }, "no line starting “\(text)”")
    }

    @Test func readsTitleTempoAndSections() {
        let sheet = sheet
        #expect(sheet.title == "Love Write")
        #expect(sheet.tempo == 70)
        let headings = sheet.lines.filter { $0.chords.isEmpty }.map(\.text)
        #expect(headings == ["Verse 1", "Pre-chorus 1", "Chorus", "Bridge", "Final Chorus"])
        #expect(!sheet.lines.contains { $0.text.contains("define") || $0.text.hasPrefix("#") })
    }

    @Test func fingerpickedVerse() throws {
        let sheet = sheet
        let first = try #require(try line("Starved", in: sheet).orderedChords.first)
        #expect(first.patternName == "Love Write · Verse 1")
        #expect(first.dynamics == .soft)
        #expect(first.beats == 4)
        let pattern = try #require(sheet.patterns.first { $0.name == "Love Write · Verse 1" })
        #expect(pattern.steps == [.bass, .string3, .string2, .string3, .string4, .string3, .string2, .string3])
    }

    @Test func twoChordsPerBarAndHolds() throws {
        let sheet = sheet
        let mama = try line("Mama", in: sheet).orderedChords
        #expect(mama.map(\.beats) == [2, 2])
        #expect(mama[0].patternName == StrumPattern.oldFaithful.name)
        let hold = try #require(try line("With this mouth", in: sheet).orderedChords.first)
        #expect(hold.symbol == "B7")
        #expect(hold.beats == 4)
        #expect(hold.patternName == StrumPattern.wholeNotes.name)
    }

    @Test func softChordIsOneStepQuieter() throws {
        let sheet = sheet
        #expect(try line("So I'll learn, to", in: sheet).orderedChords.first?.dynamics == .loud)
        let sorry = try line("I'm sorry", in: sheet).orderedChords
        #expect(sorry.map(\.symbol) == ["Cm", "G/B", "Em"])
        #expect(sorry[0].dynamics == .medium)
        #expect(sorry[1].dynamics == .loud)
        #expect(sorry.map(\.beats) == [2, 2, 4])                     // the line fills two bars
    }

    @Test func halfTimeBridgeAndFade() throws {
        let sheet = sheet
        let bridge = try #require(sheet.patterns.first { $0.name == "Love Write · Bridge" })
        #expect(bridge.beats == 8)
        #expect(bridge.steps.compactMap { $0 } == [.down, .down])
        let lines = sheet.lines.filter { $0.text.hasPrefix("So I'll learn, to") }
        #expect(lines.last?.orderedChords.first?.dynamics == .verySoft)
        let last = try line("My heart can't help it until I know how", in: sheet).orderedChords
        #expect(last.map(\.symbol) == ["G/B", "Am7", "D"])
        #expect(last[2].beats == 8)                                  // held a bar, then rings out
    }

    @Test func endingSlowsDownWithSingleStrums() throws {
        let sheet = sheet
        let finalChorus = try #require(sheet.lines.firstIndex { $0.text == "Final Chorus" })
        let ending = Array(sheet.lines[(finalChorus + 1)...])
        #expect(ending.count == 3)
        #expect(ending.map { $0.ritardando == true } == [false, true, true])
        #expect(ending[0].orderedChords.first?.dynamics == .veryLoud)
        #expect(ending[2].orderedChords.first?.patternName == StrumPattern.wholeNotes.name)

        var song = UserSong()
        song.lines = sheet.lines
        let plan = song.strumPlan(from: StrumPattern.presets + sheet.patterns)
        #expect(plan.ramps.count == 2)
        let end = try #require(plan.ramps.last?.end)
        #expect(abs(plan.tempoFactor(at: end - 1e-9) - 0.64) < 1e-3)  // two lines of slowing down
        #expect(plan.tempoFactor(at: 0) == 1)
    }

    @Test func slowingDownTakesLonger() {
        let plan = StrumPlan(.oldFaithful, ramps: [StrumPlan.TempoRamp(start: 4, end: 8)])
        #expect(abs(plan.seconds(from: 0, to: 4, secondsPerQuarter: 1) - 4) < 1e-9)
        // ∫ dq / (1 − 0.05 q) over 4 beats = −ln(0.8) / 0.05
        #expect(abs(plan.seconds(from: 4, to: 8, secondsPerQuarter: 1) - (-log(0.8) / 0.05)) < 1e-9)
        #expect(abs(plan.seconds(from: 8, to: 12, secondsPerQuarter: 1) - 4) < 1e-9)   // back in tempo
    }

    @Test func picksCanNameStrings() {
        #expect(ChordProText.strummrSteps("T:root i:G m:B a:e T:D T:A") ==
                [.bass, .string3, .string2, .string1, .string4, .string5])
        #expect(ChordProText.strummrSteps("D - D U - U D U") == StrumPattern.oldFaithful.steps)
        #expect(ChordProText.strummrSteps("T:root+a:e") == [.pinch])
        #expect(ChordProText.strummrSteps("hello") == nil)
    }

    @Test func olderSongsStillLoad() throws {
        let json = #"{"id":"\#(UUID().uuidString)","text":"la la","chords":[]}"#
        let line = try JSONDecoder().decode(LyricLine.self, from: Data(json.utf8))
        #expect(line.ritardando == nil)
    }
}
