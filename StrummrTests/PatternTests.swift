//
//  PatternTests.swift
//  StrummrTests
//
//  Custom strumming patterns: saving, 16th notes, mutes, and the warmer tone.
//

import Foundation
import Testing
@testable import Strummr

struct PatternTests {
    @Test func patternSurvivesSavingAndLoading() throws {
        let original = StrumPattern(name: "Campfire",
                                    steps: [.down, nil, .mute, .up, nil, .up, .down, .up],
                                    stepsPerQuarter: 2)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(StrumPattern.self, from: data)
        #expect(decoded == original)
        #expect(decoded.shorthand == "D - X U - U D U")
    }

    @Test func countsMatchTheFeel() {
        #expect(StrumPattern.oldFaithful.counts == ["1", "&", "2", "&", "3", "&", "4", "&"])
        #expect(StrumPattern.funk16.counts.prefix(5) == ["1", "e", "&", "a", "2"])
        #expect(StrumPattern.funk16.steps.count == 16)
        #expect(StrumPattern.presets.allSatisfy { $0.steps.count == 4 * $0.stepsPerQuarter })
        #expect(Set(StrumPattern.presets.map(\.name)).count == StrumPattern.presets.count)
    }

    @Test func switchingTo16thsKeepsTheStrumsInPlace() {
        let sixteenths = StrumPattern.oldFaithful.resampled(toStepsPerQuarter: 4)
        #expect(sixteenths.steps.count == 16)
        #expect(sixteenths.shorthand == "D - - - D - U - - - U - D - U -")
        let back = sixteenths.resampled(toStepsPerQuarter: 2)
        #expect(back.steps == StrumPattern.oldFaithful.steps)
    }

    @Test func sixteenthPatternsRenderSixteenStepsPerBar() {
        var userSong = UserSong()
        userSong.lines = [LyricLine(text: "", chords: [PlacedChord(symbol: "G", wordIndex: 0, beats: 8)])]
        let chart = userSong.chordChart()
        #expect(chart.measures.count == 2)
        let song = SongRenderer().render(chart: chart, capo: 0, pattern: .funk16, bpm: 90,
                                         countIn: false, bank: PluckBank())
        #expect(song.events.count == 32)
        // The 2nd step of a bar lands one 16th note (a quarter of a beat) after the 1st.
        let quarterSeconds = 60.0 / 90
        #expect(abs(song.events[1].time - song.events[0].time - quarterSeconds / 4) < 1e-9)
        #expect(song.events[2].direction == .mute)
    }

    @Test func mutedStrumIsShortAndQuiet() throws {
        let em = try #require(Chord(symbol: "Em"))
        let renderer = SongRenderer()
        let ringing = renderer.renderStrum(shape: em, capo: 0, direction: .down, bank: PluckBank())
        let chuck = renderer.renderStrum(shape: em, capo: 0, direction: .mute, bank: PluckBank())
        func energy(_ s: [Float], from: Int, to: Int) -> Float {
            s[min(from, s.count)..<min(to, s.count)].reduce(0) { $0 + $1 * $1 }
        }
        // Both have a hit at the start…
        #expect(energy(chuck, from: 0, to: 2_205) > 0)
        // …but the chuck is silent half a second later while the open chord still rings.
        #expect(energy(chuck, from: 22_050, to: 44_100) < 1e-6)
        #expect(energy(ringing, from: 22_050, to: 44_100) > 0.01)
    }

    @Test func takesOfTheSameNoteDifferSlightly() {
        let bank = PluckBank()
        let a = bank.pluck(midi: 55, variant: 0)
        let b = bank.pluck(midi: 55, variant: 1)
        #expect(a.count == b.count)
        #expect(a != b)
        #expect(bank.pluck(midi: 55, variant: 0) == a)     // cached and repeatable
    }

    /// The warm tone shouldn't have the bright, metallic sizzle of the old one:
    /// most of the energy right after the pick should be in the low and mid range.
    @Test func toneIsWarm() {
        let sampleRate = 44_100.0
        let samples = PluckBank.karplusStrong(midi: 52, sampleRate: sampleRate, duration: 0.5)
        let window = Array(samples[0..<4_096])
        // Energy of a simple first difference is a cheap proxy for "brightness":
        // compare the high-passed energy to the total.
        var total: Float = 0
        var high: Float = 0
        for i in 1..<window.count {
            total += window[i] * window[i]
            let d = window[i] - window[i - 1]
            high += d * d
        }
        #expect(high / total < 0.1)          // old metallic tone ≈ 0.27, new ≈ 0.02
    }

    @MainActor @Test func storeKeepsNamesUniqueAndPersists() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("patterns-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let store = PatternStore(fileURL: url)
        let first = store.save(StrumPattern(name: "Old Faithful", steps: StrumPattern.eighths.steps))
        #expect(first.name == "Old Faithful 2")                     // presets keep their names
        let second = store.save(StrumPattern(name: "Old Faithful", steps: StrumPattern.ballad.steps))
        #expect(second.name == "Old Faithful 3")

        var renamed = first
        renamed.name = "Strummy"
        store.save(renamed)
        #expect(store.custom.map(\.name) == ["Strummy", "Old Faithful 3"])

        let reloaded = PatternStore(fileURL: url)
        #expect(reloaded.custom == store.custom)
        #expect(reloaded.pattern(named: "Strummy")?.steps == StrumPattern.eighths.steps)

        reloaded.delete(second)
        #expect(PatternStore(fileURL: url).custom.map(\.name) == ["Strummy"])
    }

    @Test func songsFindCustomPatterns() {
        let custom = StrumPattern(name: "Island", steps: StrumPattern.reggae.steps)
        var song = UserSong()
        song.patternName = "Island"
        #expect(song.resolvedPattern(in: StrumPattern.presets + [custom]) == custom)
        #expect(song.pattern == .oldFaithful)                          // deleted → falls back
    }
}

struct PatternChangeTests {
    private func fourBarSong() -> UserSong {
        var song = UserSong()
        song.lines = [LyricLine(text: "", chords: ["G", "C", "D", "Em"].map { PlacedChord(symbol: $0, wordIndex: 0) })]
        return song
    }

    @Test func planPicksThePatternInUse() {
        let plan = StrumPlan(.oldFaithful, changes: [.init(start: 8, pattern: .funk16),
                                                     .init(start: 4, pattern: .ballad)])
        #expect(plan.pattern(at: 0) == .oldFaithful)
        #expect(plan.pattern(at: 3.5) == .oldFaithful)
        #expect(plan.pattern(at: 4) == .ballad)
        #expect(plan.pattern(at: 9) == .funk16)
        #expect(plan.changes.map(\.start) == [4, 8])       // kept in order
    }

    @Test func rendererSwitchesFrom8thsTo16ths() {
        let chart = fourBarSong().chordChart()
        let plan = StrumPlan(.oldFaithful, changes: [.init(start: 8, pattern: .funk16)])
        let song = SongRenderer().render(chart: chart, capo: 0, plan: plan, bpm: 100, countIn: false, bank: PluckBank())
        #expect(song.events.count == 2 * 8 + 2 * 16)
        let firstSixteenth = song.events[16]
        #expect(firstSixteenth.quarter == 8)
        #expect(firstSixteenth.measureIndex == 2)
        #expect(song.events[18].direction == .mute)          // Sixteenth funk: step 2 is a chuck
        #expect(abs(song.events[17].time - song.events[16].time - 0.6 / 4) < 1e-9)
    }

    @Test func songChordsCanChangeTheStrum() {
        var song = fourBarSong()
        let third = song.lines[0].chords[2].id
        song.setPattern(StrumPattern.ballad.name, for: third)
        let plan = song.strumPlan(from: StrumPattern.presets)
        #expect(plan.base == .oldFaithful)
        #expect(plan.changes == [.init(start: 8, pattern: .ballad)])

        // A pattern that no longer exists is ignored.
        song.setPattern("Deleted pattern", for: third)
        #expect(!song.strumPlan(from: StrumPattern.presets).hasChanges)
    }

    @Test func oldSongsStillLoad() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","symbol":"Am","wordIndex":2,"beats":4}"#
        let placed = try JSONDecoder().decode(PlacedChord.self, from: Data(json.utf8))
        #expect(placed.symbol == "Am")
        #expect(placed.patternName == nil)
    }

    @Test func chartsCanBeSavedAsSongs() {
        let chart = fourBarSong().chordChart()
        let plan = StrumPlan(.ballad, changes: [.init(start: 4, pattern: .eighths)])
        let song = UserSong(chart: chart, tempo: 88, plan: plan)
        #expect(song.patternName == StrumPattern.ballad.name)
        #expect(song.tempo == 88)
        #expect(song.playbackOrder.map(\.symbol) == ["G", "C", "D", "Em"])
        #expect(song.playbackOrder.map(\.patternName) == [nil, "Eighth notes", nil, nil])
        #expect(song.strumPlan(from: StrumPattern.presets) == plan)
    }
}

struct PatternLengthTests {
    @Test func patternsCanBeFourToEightCounts() {
        let six = StrumPattern.oldFaithful.withBeats(6)
        #expect(six.beats == 6)
        #expect(six.steps.count == 12)
        #expect(Array(six.steps.prefix(8)) == StrumPattern.oldFaithful.steps)    // the original stays
        #expect(six.steps.suffix(4).allSatisfy { $0 == nil })                    // new counts are rests
        #expect(six.counts.suffix(2) == ["6", "&"])
        #expect(six.resampled(toStepsPerQuarter: 4).steps.count == 24)

        #expect(StrumPattern.oldFaithful.withBeats(2).beats == 4)               // 4 is the shortest
        #expect(StrumPattern.oldFaithful.withBeats(12).beats == 8)              // 8 is the longest
        #expect(StrumPattern.funk16.withBeats(8).steps.count == 32)
        #expect(six.withBeats(4).steps == StrumPattern.oldFaithful.steps)
        #expect(StrumPattern.presets.allSatisfy { $0.beats == 4 })
    }

    @Test func longPatternsCarryOnAcrossBars() {
        var song = UserSong()
        song.lines = [LyricLine(text: "", chords: ["G", "C", "D", "Em"].map { PlacedChord(symbol: $0, wordIndex: 0) })]
        // 8 counts: down strums for the first bar's worth, up strums for the second.
        let twoBars = StrumPattern(name: "Two bars",
                                   steps: [StrumDirection?](repeating: .down, count: 8) + [StrumDirection?](repeating: .up, count: 8))
        let rendered = SongRenderer().render(chart: song.chordChart(), capo: 0, pattern: twoBars,
                                             bpm: 100, countIn: false, bank: PluckBank())
        #expect(rendered.events.count == 32)
        #expect(rendered.events[0].direction == .down)
        #expect(rendered.events[8].direction == .up)        // bar 2 continues the pattern…
        #expect(rendered.events[8].slot == 8)
        #expect(rendered.events[16].direction == .down)     // …and bar 3 starts it over
        #expect(rendered.events[24].direction == .up)
    }
}
