//
//  AudioTests.swift
//  StrummrTests
//

import Foundation
import Testing
@testable import Strummr

struct AudioTests {
    @Test func plucksAreInTune() {
        let sampleRate = 44_100.0
        for midi in [40, 45, 57, 64] {
            let samples = PluckBank.karplusStrong(midi: midi, sampleRate: sampleRate, duration: 0.6)
            let expected = 440 * pow(2, Double(midi - 69) / 12)
            let period = sampleRate / expected

            // Autocorrelation around the expected period finds the real one.
            let segment = Array(samples[4_410..<(4_410 + 4_410)])
            var bestLag = 0
            var bestScore = -Double.infinity
            for lag in Int(period * 0.9)...Int(period * 1.1) + 1 {
                var sum = 0.0
                for i in 0..<(segment.count - lag) {
                    sum += Double(segment[i] * segment[i + lag])
                }
                sum /= Double(segment.count - lag)
                if sum > bestScore {
                    bestScore = sum
                    bestLag = lag
                }
            }
            let measured = sampleRate / Double(bestLag)
            #expect(abs(measured - expected) / expected < 0.01, "MIDI \(midi): \(measured) Hz vs \(expected) Hz")
        }
    }

    @Test func plucksDecay() {
        let samples = PluckBank.karplusStrong(midi: 52, sampleRate: 44_100, duration: 2.5)
        let early = samples[0..<4_410].map { abs($0) }.max() ?? 0
        let late = samples[(samples.count - 4_410)...].map { abs($0) }.max() ?? 0
        #expect(early > 0.5)
        #expect(late < 0.05)
    }

    @Test func slashChordPutsBassOnLowString() throws {
        let dOverFSharp = try #require(Chord(symbol: "D/F#"))
        #expect(SongRenderer.playbackNotes(for: dOverFSharp, capo: 0) == [42, 50, 57, 62, 66])
        let g = try #require(Chord(symbol: "G"))
        #expect(SongRenderer.playbackNotes(for: g, capo: 2) == [45, 49, 52, 57, 61, 69])
    }

    @Test func strumsFollowPatternAndChordChanges() throws {
        let chart = ChordAnalyzer().analyze(try SampleSong.load())
        let shapes = chart.transposed(by: -1)  // capo 1
        let song = SongRenderer().render(chart: shapes,
                                         capo: 1,
                                         pattern: .oldFaithful,
                                         bpm: 92,
                                         countIn: true,
                                         bank: PluckBank())

        #expect(song.events.count == 9 * 8)                        // 9 bars of eighth notes
        let countIn = 4 * 60.0 / 92
        #expect(abs(song.countInDuration - countIn) < 1e-9)
        #expect(abs((song.events.first?.time ?? 0) - countIn) < 1e-9)

        // Bar 8 changes chord on beat 3, where Old Faithful normally rests: it must still strum.
        let bar8Beat3 = try #require(song.events.first { $0.measureIndex == 7 && $0.slot == 4 })
        #expect(bar8Beat3.direction == .down)
        #expect(bar8Beat3.chord.guitarSymbol == "D7")

        let peak = song.samples.map { abs($0) }.max() ?? 0
        #expect(peak > 0.1 && peak <= 0.9001)
    }

    @Test func singleStrumIsAudible() throws {
        let samples = SongRenderer().renderStrum(shape: try #require(Chord(symbol: "Em")),
                                                 capo: 0,
                                                 bank: PluckBank())
        #expect(samples.count > 44_100)
        #expect((samples.map { abs($0) }.max() ?? 0) > 0.1)
    }

    @Test func patternShorthand() {
        #expect(StrumPattern.oldFaithful.shorthand == "D - D U - U D U")
    }
}
