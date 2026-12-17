//
//  RecordingTests.swift
//  StrummrTests
//
//  Audio → chords: the analyzer listens to a strummed song Strummr renders itself,
//  where the right answer is known.
//

import Foundation
import Testing
@testable import Strummr

struct RecordingTests {
    /// G – C – D – Em, four beats each, strummed in Old Faithful at 100 BPM.
    private func renderedSong() -> (samples: [Float], chart: ChordChart) {
        var song = UserSong()
        let symbols = Array(repeating: ["G", "C", "D", "Em"], count: 4).flatMap { $0 }
        song.lines = [LyricLine(text: "", chords: symbols.map { PlacedChord(symbol: $0, wordIndex: 0) })]
        let chart = song.chordChart()
        let sampleRate = AudioChordAnalyzer.sampleRate
        let rendered = SongRenderer(sampleRate: sampleRate).render(chart: chart, capo: 0, pattern: .oldFaithful,
                                                                  bpm: 100, countIn: false,
                                                                  bank: PluckBank(sampleRate: sampleRate))
        return (rendered.samples, chart)
    }

    private func isMinor(_ label: AudioChordAnalyzer.Label) -> Bool {
        AudioChordAnalyzer.qualities[label.quality].quality == .minor
            || AudioChordAnalyzer.qualities[label.quality].quality == .minor7
    }

    @Test func hearsTheChordsAndTheTempo() throws {
        let (samples, chart) = renderedSong()
        let detection = try AudioChordAnalyzer().detect(samples: samples)

        // Tempo: right, or exactly double/half (both still give a playable chart).
        let ratio = detection.bpm / 100
        #expect([0.5, 1, 2].contains { abs(ratio - $0) < 0.04 * $0 }, "heard \(detection.bpm) BPM")

        // Chords: compare each heard beat with the chord actually sounding a moment after it.
        var correct = 0, total = 0
        for (time, label) in zip(detection.beatTimes, detection.labels) {
            let quarter = (time + 0.1) / 0.6
            guard let truth = chart.entries.first(where: { $0.start <= quarter && quarter < $0.end }) else { continue }
            total += 1
            guard let label else { continue }
            let truthMinor = truth.chord.quality == .minor
            if label.root == truth.chord.root.value, isMinor(label) == truthMinor { correct += 1 }
        }
        #expect(total > 40)
        #expect(Double(correct) / Double(total) > 0.85, "\(correct) of \(total) beats right")
    }

    @Test func buildsAPlayableChart() throws {
        let (samples, _) = renderedSong()
        let chart = try AudioChordAnalyzer().analyze(samples: samples, title: "Test")
        #expect(chart.source == .recording)
        let expected: Set<String> = ["G", "C", "D", "Em"]
        #expect(Set(chart.uniqueChords.map(\.guitarSymbol)).isSuperset(of: expected))
        // Almost all of the song should be those four chords.
        let total = chart.entries.reduce(0) { $0 + $1.duration }
        let right = chart.entries.filter { expected.contains($0.chord.guitarSymbol) }.reduce(0) { $0 + $1.duration }
        #expect(right / total > 0.9)
        #expect(chart.measures.allSatisfy { $0.length == 4 })
        // Entries cover the song without gaps.
        for (a, b) in zip(chart.entries, chart.entries.dropFirst()) {
            #expect(abs(a.end - b.start) < 1e-9)
        }
        #expect(chart.key.tonic.value == 7 && !chart.key.isMinor)        // G major
    }

    @Test func chartStartsOnTheDownbeat() throws {
        typealias L = AudioChordAnalyzer.Label
        let g = L(root: 7, quality: 0), c = L(root: 0, quality: 0), d = L(root: 2, quality: 0)
        let labels: [L?] = [nil, g, g, g, g, c, c, c, c, d, d]
        let detection = AudioChordAnalyzer.Detection(bpm: 96,
                                                     beatTimes: labels.indices.map { Double($0) * 0.625 },
                                                     labels: labels,
                                                     scores: labels.map { $0 == nil ? 0 : 0.9 },
                                                     phase: 1,
                                                     tuning: 0,
                                                     beatChroma: labels.map { _ in [Double](repeating: 1, count: 12) })
        let chart = try AudioChordAnalyzer().chart(from: detection, title: "Pickup")
        #expect(chart.entries.map(\.chord.guitarSymbol) == ["G", "C", "D"])
        #expect(chart.entries.map(\.start) == [0, 4, 8])
        #expect(chart.entries.last?.duration == 2)
        #expect(chart.measures.count == 3)
        #expect(chart.tempo == 96)
    }

    @Test func silenceIsRejected() {
        let silence = [Float](repeating: 0, count: Int(AudioChordAnalyzer.sampleRate * 6))
        #expect(throws: (any Error).self) {
            _ = try AudioChordAnalyzer().analyze(samples: silence, title: "Silence")
        }
        #expect(throws: AudioChordAnalyzer.AnalysisError.self) {
            _ = try AudioChordAnalyzer().analyze(samples: [0, 0, 0], title: "Blip")
        }
    }

    @Test func fftMatchesASineWave() {
        // A 440 Hz sine should peak in the bin nearest 440 Hz.
        let size = 8192
        let sr = AudioChordAnalyzer.sampleRate
        let samples = (0..<size).map { Float(sin(2 * Double.pi * 440 * Double($0) / sr)) }
        var magnitudes = [Float](repeating: 0, count: size / 2 + 1)
        Spectrum(size: size).magnitudes(of: samples, start: 0, into: &magnitudes)
        let peak = magnitudes.indices.max { magnitudes[$0] < magnitudes[$1] } ?? 0
        #expect(abs(Double(peak) * sr / Double(size) - 440) < sr / Double(size))
        // numpy-style scaling: a unit sine under a Hann window peaks near size/4.
        #expect(abs(Double(magnitudes[peak]) - Double(size) / 4) < Double(size) / 10)
    }
}
