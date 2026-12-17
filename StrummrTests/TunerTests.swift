//
//  TunerTests.swift
//  StrummrTests
//

import Foundation
import Testing
@testable import Strummr

struct TunerTests {
    let sampleRate = 48_000.0

    private func cents(_ measured: Double, _ expected: Double) -> Double {
        1200 * log2(measured / expected)
    }

    @Test func detectsEveryOpenString() throws {
        let detector = PitchDetector(sampleRate: sampleRate)
        for string in GuitarString.standard {
            // A synthesized pluck of the string, analyzed shortly after the attack.
            let pluck = PluckBank.karplusStrong(midi: string.midi, sampleRate: sampleRate, duration: 0.5)
            let slice = Array(pluck[4_800..<(4_800 + 4_096)])
            let reading = try #require(detector.detect(slice), "No pitch for \(string.fullName)")
            #expect(abs(cents(reading.frequency, string.frequency)) < 2,
                    "\(string.fullName): \(reading.frequency) Hz vs \(string.frequency) Hz")
            #expect(reading.clarity > 0.8)
        }
    }

    @Test func detectsASlightlyFlatSine() throws {
        let detector = PitchDetector(sampleRate: sampleRate)
        let target = 110.0 * pow(2, -12.0 / 1200)   // A2, 12 cents flat
        let samples = (0..<4_096).map { Float(0.5 * sin(2 * .pi * target * Double($0) / sampleRate)) }
        let reading = try #require(detector.detect(samples))
        #expect(abs(TunerMath.cents(reading.frequency, from: 45) - (-12)) < 1)
    }

    @Test func ignoresSilence() {
        let detector = PitchDetector(sampleRate: sampleRate)
        #expect(detector.detect([Float](repeating: 0, count: 4_096)) == nil)
        #expect(detector.detect((0..<4_096).map { _ in Float.random(in: -0.001...0.001) }) == nil)
    }

    @Test func picksTheNearestString() {
        #expect(TunerMath.nearestString(to: 81.0).fullName == "E2")
        #expect(TunerMath.nearestString(to: 112.0).fullName == "A2")
        #expect(TunerMath.nearestString(to: 200.0).fullName == "G3")
        #expect(TunerMath.nearestString(to: 330.0).number == 1)
    }

    @Test func noteMath() {
        #expect(TunerMath.nearestNote(to: 440) == 69)
        #expect(abs(TunerMath.frequency(ofMIDI: 40) - 82.4069) < 0.001)
        #expect(abs(TunerMath.cents(446.0, from: 69) - 23.45) < 0.1)
    }
}

struct StringMappingTests {
    @Test func stringsAreEADGBE() {
        let strings = GuitarString.standard
        #expect(strings.map(\.name) == ["E", "A", "D", "G", "B", "E"])
        #expect(strings.map(\.midi) == [40, 45, 50, 55, 59, 64])            // E2 A2 D3 G3 B3 E4
        #expect(strings.map(\.number) == [6, 5, 4, 3, 2, 1])
        #expect(strings.map(\.caption) == ["E2", "A2", "D3", "G3", "B3", "E4"])
        #expect(strings.first?.spokenName == "low E string (6th)")
        #expect(strings.last?.spokenName == "high E string (1st)")
        #expect(abs(strings[0].frequency - 82.41) < 0.01)
        #expect(abs(strings[5].frequency - 329.63) < 0.01)
    }

    @Test func eachStringIsRecognizedEvenWhenOutOfTune() {
        for string in GuitarString.standard {
            for cents in [-40.0, 0, 40] {
                let frequency = string.frequency * pow(2, cents / 1200)
                #expect(TunerMath.nearestString(to: frequency) == string, "\(string.fullName) \(cents)")
            }
        }
    }

    @MainActor @Test func homeChordUsesAllSixStrings() throws {
        // C/G: every string rings, and every note is a C, E or G (before the capo).
        let shape = FretboardHome.chordShape
        #expect(shape.count == 6)
        for (string, fret) in shape.enumerated() {
            let fret = try #require(fret, "string \(string) is muted")
            let pitchClass = (FretboardHome.openStrings[string] + fret) % 12
            #expect([0, 4, 7].contains(pitchClass), "string \(string)")
        }
        #expect(FretboardHome.openStrings == GuitarString.standard.map(\.midi))
    }
}
