//
//  SongFeelTests.swift
//  StrummrTests
//
//  Stops, volume, ghost strums, line-cliché shapes and the chord sheet directives (v23).
//

import Foundation
import Testing
@testable import Strummr

struct SongFeelTests {
    private func song(_ chords: [(String, Int)], dynamics: [Int: Dynamics] = [:]) -> UserSong {
        var song = UserSong()
        song.tempo = 120
        song.lines = [LyricLine(text: "", chords: chords.enumerated().map { k, item in
            PlacedChord(symbol: item.0, wordIndex: 0, beats: item.1, dynamics: dynamics[k])
        })]
        return song
    }

    @Test func clicheShapesMatchTheSheet() throws {
        let expected: [String: [Int?]] = [
            "D": [nil, nil, 0, 2, 3, 2], "Dmaj7": [nil, nil, 0, 2, 2, 2],
            "D7": [nil, nil, 0, 2, 1, 2], "D6": [nil, nil, 0, 2, 0, 2],
            "Bm": [nil, 2, 4, 4, 3, 2], "Bm(maj7)": [nil, 2, 4, 3, 3, 2],
            "Bm7": [nil, 2, 4, 2, 3, 2], "Bm6": [nil, 2, 4, 1, 3, 2],
        ]
        for (symbol, frets) in expected {
            let chord = try #require(Chord(symbol: symbol), "\(symbol) didn't parse")
            #expect(GuitarVoicings.voicing(for: chord)?.frets == frets, "\(symbol)")
        }
    }

    @Test func stopsLeaveSilenceAndHaveNoChartEntry() {
        var song = song([("G", 2), (PlacedChord.restSymbol, 2), ("G", 4)])
        song.patternName = StrumPattern.wholeNotes.name
        let chart = song.chordChart()
        #expect(chart.entries.map(\.id) == [0, 2])                       // the stop has no entry
        #expect(chart.entries.map(\.start) == [0, 4])

        let rendered = SongRenderer().render(chart: chart, capo: 0,
                                             plan: song.strumPlan(from: [StrumPattern.wholeNotes]),
                                             bpm: 120, countIn: false, bank: PluckBank())
        let rate = rendered.sampleRate
        let gap = rendered.samples[Int(1.15 * rate)..<Int(1.95 * rate)]   // beats 2.3–3.9
        let ringing = rendered.samples[Int(0.2 * rate)..<Int(0.9 * rate)]
        #expect((gap.map { abs($0) }.max() ?? 1) < 0.001)
        #expect((ringing.map { abs($0) }.max() ?? 0) > 0.05)
    }

    @Test func volumeChangesAndBuilds() {
        let song = song([("D", 4), ("Bm", 4), ("A", 4), ("G", 4)],
                        dynamics: [0: .soft, 2: .build, 3: .loud])
        let plan = song.strumPlan(from: StrumPattern.presets)
        #expect(plan.volume(at: 1) == Dynamics.soft.level)
        #expect(plan.volume(at: 5) == Dynamics.soft.level)                // keeps going until changed
        #expect(abs(plan.volume(at: 10) - (0.45 + (1.35 - 0.45) * 0.5)) < 1e-4)   // halfway up
        #expect(plan.volume(at: 13) == Dynamics.loud.level)
        #expect(PlacedChord(symbol: "D", wordIndex: 0).dynamics == nil)
    }

    @Test func dynamicsSurviveSaving() throws {
        let chord = PlacedChord(symbol: "A", wordIndex: 0, dynamics: .build)
        let data = try JSONEncoder().encode(chord)
        #expect(try JSONDecoder().decode(PlacedChord.self, from: data).dynamics == .build)
        // Older saves have no "dynamics" field.
        let old = #"{"id":"\#(UUID().uuidString)","symbol":"A","wordIndex":0,"beats":4,"betweenWords":false}"#
        #expect(try JSONDecoder().decode(PlacedChord.self, from: Data(old.utf8)).dynamics == nil)
    }

    @Test func ghostStrumsAreQuiet() {
        // Half-time: a full strum on beat 1, a ghost on beat 3.
        var song = song([("D", 4)])
        song.patternName = StrumPattern.halfTime.name
        #expect(StrumPattern.halfTime.steps.compactMap { $0 } == [.down, .ghost])
        let rendered = SongRenderer().render(chart: song.chordChart(), capo: 0,
                                             plan: song.strumPlan(from: StrumPattern.presets),
                                             bpm: 120, countIn: false, bank: PluckBank())
        let rate = rendered.sampleRate
        func energy(_ range: Range<Double>) -> Float {
            rendered.samples[Int(range.lowerBound * rate)..<Int(range.upperBound * rate)].reduce(0) { $0 + $1 * $1 }
        }
        let full = energy(0.0..<0.25)
        let ghost = energy(1.0..<1.25)
        #expect(ghost > 0)
        #expect(ghost < full * 0.5)
    }

    @Test func sheetDirectivesImport() throws {
        let sheet = ChordProText.sheet(from: """
        Title: Not a Little
        Tempo: 125 BPM

        Verse 1
        Volume: soft
        Strum: Half-time
        D                                  Dmaj7
        I grew up starving for a touch I lacked,
        Bm7:4               Bm6:4           A:3 (once)  N.C.:1
        I saw you flinch, and I watched you look away.

        Chorus
        Volume: loud
        Count:  1  &  2  &  3  &  4  &
        Strum:  D     D  U  D  U  D  U
        G                    A
        My mother said, eat too much and you'll get sick,
        Bm                 Bm(maj7)
        Your first line here
        G:4                Gm:3 (ring)   N.C.:1
        Your third line here
        Strum: Driving downs
        A:4 (build)
        """)
        #expect(sheet.tempo == 125)

        let verse = sheet.lines[1].orderedChords
        #expect(verse.map(\.symbol) == ["D", "Dmaj7"])
        #expect(verse[0].patternName == StrumPattern.halfTime.name)
        #expect(verse[0].dynamics == .soft)

        let stopLine = sheet.lines[2].orderedChords
        #expect(stopLine.map(\.symbol) == ["Bm7", "Bm6", "A", "N.C."])
        #expect(stopLine.map(\.beats) == [4, 4, 3, 1])
        #expect(stopLine[2].patternName == StrumPattern.wholeNotes.name)   // "(once)"

        let chorus = sheet.lines[4].orderedChords
        #expect(chorus[0].dynamics == .loud)
        let custom = try #require(sheet.patterns.first)
        #expect(sheet.patterns.count == 1)
        #expect(custom.name == "Not a Little · Chorus")
        #expect(custom.steps == [.down, nil, .down, .up, .down, .up, .down, .up])
        #expect(chorus[0].patternName == custom.name)

        #expect(sheet.lines[5].orderedChords.map(\.symbol) == ["Bm", "Bm(maj7)"])
        let ring = sheet.lines[6].orderedChords
        #expect(ring.map(\.symbol) == ["G", "Gm", "N.C."])
        #expect(ring[1].patternName == StrumPattern.wholeNotes.name)

        let build = try #require(sheet.lines[7].orderedChords.first)
        #expect(build.symbol == "A")
        #expect(build.dynamics == .build)
        #expect(build.patternName == StrumPattern.eighthDowns.name)
    }

    @Test func strumRowsWithoutACount() {
        let pattern = ChordProText.pattern(strumRow: "Strum: D - D U - U D U", countRow: nil)
        #expect(pattern?.steps == [.down, nil, .down, .up, nil, .up, .down, .up])
        #expect(pattern?.stepsPerQuarter == 2)
        #expect(ChordProText.pattern(strumRow: "Strum: hello there", countRow: nil) == nil)
    }

    @MainActor @Test func importedPatternsAreSavedOnce() {
        let store = PatternStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("patterns-\(UUID().uuidString).json"))
        let pattern = StrumPattern(name: "Song · Chorus", steps: [.down, nil, .down, .up, .down, .up, .down, .up])
        let first = store.adopt([pattern])
        let second = store.adopt([pattern])
        #expect(first["Song · Chorus"] == "Song · Chorus")
        #expect(second["Song · Chorus"] == "Song · Chorus")
        #expect(store.all.filter { $0.name.hasPrefix("Song") }.count == 1)
    }
}
