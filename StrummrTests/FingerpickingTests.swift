//
//  FingerpickingTests.swift
//  StrummrTests
//
//  Picked strings, how long they ring, and telling strummed, fingerpicked and
//  one-strum-per-chord recordings apart (v25).
//

import Foundation
import Testing
@testable import Strummr

struct FingerpickingTests {
    private func chart(_ chords: [(String, Int)]) -> ChordChart {
        var song = UserSong()
        song.lines = [LyricLine(text: "", chords: chords.map { PlacedChord(symbol: $0.0, wordIndex: 0, beats: $0.1) })]
        return song.chordChart()
    }

    @Test func picksChooseTheRightStrings() {
        // Six notes, low to high (like G: 320003).
        #expect(StrumDirection.bass.noteIndices(count: 6) == [0])
        #expect(StrumDirection.altBass.noteIndices(count: 6) == [1])
        #expect(StrumDirection.string3.noteIndices(count: 6) == [3])
        #expect(StrumDirection.string2.noteIndices(count: 6) == [4])
        #expect(StrumDirection.string1.noteIndices(count: 6) == [5])
        #expect(StrumDirection.pinch.noteIndices(count: 6) == [0, 5])
        #expect(StrumDirection.up.noteIndices(count: 6) == [2, 3, 4, 5])
        #expect(StrumDirection.down.noteIndices(count: 6) == [0, 1, 2, 3, 4, 5])
        // Four notes (D: xx0232): the bass is the open D.
        #expect(StrumDirection.bass.noteIndices(count: 4) == [0])
        #expect(StrumDirection.string1.noteIndices(count: 4) == [3])
        #expect(StrumPattern.travisPicking.isFingerpicking)
        #expect(!StrumPattern.oldFaithful.isFingerpicking)
    }

    @Test func pickedStringsKeepRinging() {
        // Arpeggio at 120 BPM (8th = 0.25 s): B 3 2 1 2 3 2 3, G for a bar, then C.
        let prepared = SongRenderer().prepare(chart: chart([("G", 4), ("C", 4)]), capo: 0,
                                              plan: StrumPlan(.arpeggio), bpm: 120, countIn: false)
        let strums = prepared.strums
        #expect(strums.count == 16)
        #expect(strums[0].direction == .bass)
        #expect(abs(strums[0].cutTime - 2.0) < 1e-6)        // the bass rings until C comes in
        #expect(strums[1].direction == .string3)
        #expect(abs(strums[1].cutTime - 1.25) < 1e-6)       // until string 3 is picked again
    }

    @Test func strumsStillStopAtTheNextStrum() {
        let prepared = SongRenderer().prepare(chart: chart([("G", 4), ("C", 4)]), capo: 0,
                                              plan: StrumPlan(.oldFaithful), bpm: 100, countIn: false)
        for (strum, next) in zip(prepared.strums, prepared.strums.dropFirst()) {
            #expect(abs(strum.cutTime - next.time) < 1e-9)
        }
    }

    @Test func chordChangesWhilePickingPlayTheBass() {
        let pattern = StrumPattern(name: "Sparse", steps: [.bass, nil, nil, nil, .string1, nil, nil, nil])
        // C comes in on beat 2, where the pattern rests.
        let events = SongRenderer().strumEvents(chart: chart([("G", 1), ("C", 3)]), plan: StrumPlan(pattern))
        let change = events.first { $0.entryID == 1 }
        #expect(change?.direction == .bass)
        #expect(change?.isAddedForChordChange == true)
    }

    @MainActor @Test func editorCyclesThroughStrings() {
        #expect(StrumPatternEditor.next(after: nil, picking: true) == .bass)
        #expect(StrumPatternEditor.next(after: .bass, picking: true) == .altBass)
        #expect(StrumPatternEditor.next(after: .pinch, picking: true) == nil)
        #expect(StrumPatternEditor.next(after: .down, picking: true) == .bass)
        #expect(StrumPatternEditor.next(after: .mute) == nil)
    }

    @Test func sheetsCanSpellOutPicking() {
        let pattern = ChordProText.pattern(strumRow: "Strum: B 3 2 1 2 3 2 3", countRow: nil)
        #expect(pattern?.steps == StrumPattern.arpeggio.steps)
        #expect(StrumPattern.arpeggio.shorthand == "B 3 2 1 2 3 2 3")
    }

    // MARK: - Hearing the style of a recording

    private func style(of pattern: StrumPattern, bpm: Double) throws -> PlayingStyle? {
        let symbols = Array(repeating: ["G", "C", "D", "Em"], count: 4).flatMap { $0 }
        let chart = chart(symbols.map { ($0, 4) })
        let sampleRate = AudioChordAnalyzer.sampleRate
        let rendered = SongRenderer(sampleRate: sampleRate).render(chart: chart, capo: 0, pattern: pattern,
                                                                  bpm: bpm, countIn: false,
                                                                  bank: PluckBank(sampleRate: sampleRate))
        return try AudioChordAnalyzer().detect(samples: rendered.samples).style
    }

    @Test func hearsStrumming() throws {
        #expect(try style(of: .oldFaithful, bpm: 100) == .strummed)
    }

    @Test func hearsFingerpicking() throws {
        #expect(try style(of: .arpeggio, bpm: 100) == .fingerpicked)
        #expect(try style(of: .simplePicking, bpm: 100) == .fingerpicked)
    }

    @Test func hearsOneStrumPerChord() throws {
        #expect(try style(of: .wholeNotes, bpm: 80) == .singleStrums)
    }

    @Test func recordingsStartOnAMatchingPattern() {
        #expect(PlayingStyle.fingerpicked.suggestedPattern(bpm: 80) == .arpeggio)
        #expect(PlayingStyle.fingerpicked.suggestedPattern(bpm: 110) == .travisPicking)
        #expect(PlayingStyle.singleStrums.suggestedPattern(bpm: 90) == .wholeNotes)
        #expect(PlayingStyle.strummed.suggestedPattern(bpm: 100) == .oldFaithful)
    }
}
