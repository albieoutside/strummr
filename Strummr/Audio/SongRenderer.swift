//
//  SongRenderer.swift
//  Strummr
//
//  Turns a chord chart into audio: for every eighth note, look up the chord,
//  apply the strumming pattern, and strum the guitar voicing string by string
//  (low → high for a down-strum, high → low for an up-strum). Timing is
//  sample-accurate. For playback, GuitarAudioEngine mixes the first couple of
//  seconds, starts playing, and mixes the rest in the background (see `prepare`
//  and `mix`). Mixing uses Accelerate so it stays fast even in Debug builds.
//

import Accelerate
import Foundation

nonisolated struct StrumEvent: Hashable, Sendable {
    /// Seconds from the start of the rendered audio.
    var time: Double
    var measureIndex: Int
    /// Step inside the measure for the pattern in use (8ths: 0 = beat 1, 1 = "and" of 1…;
    /// 16ths: 0 = 1, 1 = "e", 2 = "and", 3 = "a").
    var slot: Int
    /// Position in the chart, in quarter notes (used to find the pattern in use).
    var quarter: Double
    /// True on the beat (gets a slightly stronger strum).
    var onBeat: Bool
    /// nil = this eighth note is a rest in the pattern; the chord keeps ringing.
    var direction: StrumDirection?
    /// The pattern rests here, but the chord changes, so it's strummed anyway.
    var isAddedForChordChange = false
    /// How loud (1 = medium), from the song's dynamics.
    var gain: Float = 1
    /// The shape being played.
    var chord: Chord
    /// Which chart entry this belongs to (lets the song builder highlight the chord).
    var entryID: Int
}

nonisolated struct RenderedSong: Sendable {
    var samples: [Float]
    var sampleRate: Double
    var events: [StrumEvent]
    var countInDuration: Double

    var duration: Double { Double(samples.count) / sampleRate }
}

/// One strum, ready to mix.
nonisolated struct ScheduledStrum: Sendable {
    var time: Double
    /// When it stops ringing: one of its strings is played again, the chord changes, or a stop.
    var cutTime: Double
    var chord: Chord
    var direction: StrumDirection
    var onBeat: Bool
    var gain: Float
}

/// Everything needed to mix a song, worked out up front (cheap) so the audio can be
/// mixed in pieces.
nonisolated struct PreparedSong: Sendable {
    var events: [StrumEvent]
    var strums: [ScheduledStrum]
    var capo: Int
    var countInBeats: Int
    var beatSeconds: Double
    var countInDuration: Double
    /// Including the ring-out at the end.
    var duration: Double
    var sampleRate: Double

    var sampleCount: Int { Int(duration * sampleRate) + 1 }
}

nonisolated struct SongRenderer: Sendable {
    var sampleRate: Double = 44_100
    /// Gap between strings within one down-strum (up-strums and mutes are quicker).
    var strumSpread = 0.013
    /// How quickly the previous chord is muted when the next strum hits.
    var releaseTime = 0.06
    /// Extra time after the last bar so the final chord can ring out.
    var ringOut = 2.0
    var level: Float = 0.3

    init(sampleRate: Double = 44_100) {
        self.sampleRate = sampleRate
    }

    /// - Parameters:
    ///   - chart: the chart of **shapes** you finger (already transposed down by the capo).
    ///   - capo: capo fret; raises every string by this many semitones.
    func render(chart: ChordChart,
                capo: Int,
                pattern: StrumPattern,
                bpm: Double,
                fromMeasure: Int = 0,
                countIn: Bool,
                bank: PluckBank) -> RenderedSong {
        render(chart: chart, capo: capo, plan: StrumPlan(pattern), bpm: bpm,
               fromMeasure: fromMeasure, countIn: countIn, bank: bank)
    }

    /// Same, but the strumming pattern can change partway through (see `StrumPlan`).
    func render(chart: ChordChart,
                capo: Int,
                plan: StrumPlan,
                bpm: Double,
                fromMeasure: Int = 0,
                countIn: Bool,
                bank: PluckBank) -> RenderedSong {
        let measures = chart.measures
        guard measures.indices.contains(fromMeasure), bpm > 0 else {
            return RenderedSong(samples: [], sampleRate: sampleRate, events: [], countInDuration: 0)
        }

        let prepared = prepare(chart: chart, capo: capo, plan: plan, bpm: bpm,
                               fromMeasure: fromMeasure, countIn: countIn)
        var samples = [Float](repeating: 0, count: prepared.sampleCount)
        addClicks(prepared, into: &samples)
        mix(prepared, strums: prepared.strums.indices, into: &samples, bank: bank)
        normalize(&samples)
        return RenderedSong(samples: samples, sampleRate: sampleRate, events: prepared.events,
                            countInDuration: prepared.countInDuration)
    }

    /// Works out every strum (when, which chord, how loud, when it's silenced) without
    /// making any sound. Fast: no audio is mixed here.
    /// `fromQuarter` starts partway through a bar (say, where a lyric line begins);
    /// otherwise playback starts at the top of bar `fromMeasure`.
    func prepare(chart: ChordChart,
                 capo: Int,
                 plan: StrumPlan,
                 bpm: Double,
                 fromMeasure requestedMeasure: Int = 0,
                 fromQuarter: Double? = nil,
                 countIn: Bool) -> PreparedSong {
        let measures = chart.measures
        let fromMeasure = fromQuarter.flatMap { quarter in
            measures.firstIndex { quarter >= $0.start - 1e-6 && quarter < $0.end - 1e-6 }
        } ?? requestedMeasure
        guard measures.indices.contains(fromMeasure), bpm > 0 else {
            return PreparedSong(events: [], strums: [], capo: capo, countInBeats: 0, beatSeconds: 0.5,
                                countInDuration: 0, duration: 0, sampleRate: sampleRate)
        }

        let secondsPerQuarter = 60.0 / bpm
        let firstMeasure = measures[fromMeasure]
        let countInBeats = countIn ? firstMeasure.beats : 0
        let beatSeconds = firstMeasure.beatLength * secondsPerQuarter
        let countInDuration = Double(countInBeats) * beatSeconds
        let startQuarter = max(firstMeasure.start, fromQuarter ?? firstMeasure.start)

        // 1. Decide what happens on every step (8th or 16th note).
        let events = strumEvents(chart: chart, plan: plan, bpm: bpm, fromMeasure: fromMeasure,
                                 fromQuarter: startQuarter, countInDuration: countInDuration)

        let songEnd = countInDuration + plan.seconds(from: startQuarter, to: measures.last?.end ?? startQuarter,
                                                     secondsPerQuarter: secondsPerQuarter)
        let totalDuration = songEnd + ringOut

        // 2. A chord followed by a stop (N.C.) is silenced where the stop starts.
        let starts = Set(chart.entries.map { ($0.start * 1000).rounded() })
        let songEndQuarter = measures.last?.end ?? 0
        var stopTimes: [Int: Double] = [:]
        for entry in chart.entries where entry.end < songEndQuarter - 1e-6 && !starts.contains((entry.end * 1000).rounded()) {
            stopTimes[entry.id] = countInDuration + plan.seconds(from: startQuarter, to: entry.end,
                                                                 secondsPerQuarter: secondsPerQuarter)
        }

        // 3. Each strum rings until one of its strings is played again or the chord
        //    changes. For strumming that's the next strum; a picked string keeps ringing
        //    while the other strings are picked (that's what makes fingerpicking flow).
        let played = events.filter { $0.direction != nil }
        var noteCounts: [Chord: Int] = [:]
        func strings(of event: StrumEvent) -> Set<Int> {
            guard let direction = event.direction else { return [] }
            let count: Int
            if let known = noteCounts[event.chord] {
                count = known
            } else {
                count = Self.playbackNotes(for: event.chord, capo: capo).count
                noteCounts[event.chord] = count
            }
            return Set(direction.noteIndices(count: count))
        }
        let playedStrings = played.map(strings(of:))
        var strums: [ScheduledStrum] = []
        strums.reserveCapacity(played.count)
        for (i, event) in played.enumerated() {
            guard let direction = event.direction else { continue }
            var next = totalDuration
            var j = i + 1
            while j < played.count, j < i + 256 {
                if played[j].entryID != event.entryID || !playedStrings[j].isDisjoint(with: playedStrings[i]) {
                    next = played[j].time
                    break
                }
                j += 1
            }
            if j == i + 256, j < played.count { next = played[j].time }
            let cut = min(next, stopTimes[event.entryID] ?? .infinity)
            strums.append(ScheduledStrum(time: event.time, cutTime: cut, chord: event.chord,
                                         direction: direction, onBeat: event.onBeat, gain: event.gain))
        }

        return PreparedSong(events: events, strums: strums, capo: capo, countInBeats: countInBeats,
                            beatSeconds: beatSeconds, countInDuration: countInDuration,
                            duration: totalDuration, sampleRate: sampleRate)
    }

    func addClicks(_ song: PreparedSong, into samples: inout [Float]) {
        for beat in 0..<song.countInBeats {
            addClick(into: &samples, at: Double(beat) * song.beatSeconds, accented: beat == 0)
        }
    }

    /// Mixes some of the song's strums (by index) into `samples`.
    func mix(_ song: PreparedSong, strums range: Range<Int>, into samples: inout [Float], bank: PluckBank) {
        for index in range where song.strums.indices.contains(index) {
            let strum = song.strums[index]
            addStrum(into: &samples,
                     shape: strum.chord,
                     capo: song.capo,
                     direction: strum.direction,
                     onBeat: strum.onBeat,
                     gain: strum.gain,
                     at: strum.time,
                     mutedAt: strum.cutTime,
                     bank: bank)
        }
    }

    /// Gently keeps loud passages from clipping (instead of normalizing, which needs the
    /// whole song first).
    static func limit(_ samples: [Float]) -> [Float] {
        guard !samples.isEmpty else { return samples }
        let ceiling: Float = 0.95
        var scaled = [Float](repeating: 0, count: samples.count)
        var inverse = 1 / ceiling
        vDSP_vsmul(samples, 1, &inverse, &scaled, 1, vDSP_Length(samples.count))
        var result = [Float](repeating: 0, count: samples.count)
        var count = Int32(samples.count)
        vvtanhf(&result, scaled, &count)
        var gain = ceiling
        let length = vDSP_Length(samples.count)
        result.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            vDSP_vsmul(base, 1, &gain, base, 1, length)
        }
        return result
    }

    /// What happens on every step (8th or 16th note) of the chart, without making any sound.
    /// Used for playback and to draw the bars in the song builder.
    func strumEvents(chart: ChordChart, plan: StrumPlan, bpm: Double = 100,
                     fromMeasure: Int = 0, fromQuarter: Double? = nil,
                     countInDuration: Double = 0) -> [StrumEvent] {
        let measures = chart.measures
        guard measures.indices.contains(fromMeasure), bpm > 0 else { return [] }
        let secondsPerQuarter = 60.0 / bpm
        let startQuarter = max(measures[fromMeasure].start, fromQuarter ?? measures[fromMeasure].start)

        var events: [StrumEvent] = []
        var previousEntryID: Int? = nil
        for measure in measures[fromMeasure...] {
            // Walk through the bar step by step. The step size comes from the pattern in
            // use at that moment, so a bar can switch from 8ths to 16ths when the pattern changes.
            var quarter = measure.start
            while quarter < measure.end - 1e-6 {
                let pattern = plan.pattern(at: quarter)
                let offset = quarter - measure.start
                let perQuarter = Double(pattern.stepsPerQuarter)
                // A pattern that fits in a bar starts over at every bar line. One that's longer
                // than the bar (say 8 counts in 4/4) keeps going across bar lines instead.
                let slot = Double(pattern.beats) > measure.length + 1e-6
                    ? Int(((quarter - plan.patternStart(at: quarter)) * perQuarter).rounded())
                    : Int((offset * perQuarter).rounded())
                defer { quarter += pattern.stepLength }
                // Starting partway through the bar: skip the steps before the start.
                guard quarter >= startQuarter - 1e-6 else { continue }

                guard let entry = chart.entries.first(where: {
                    $0.start <= quarter + 1e-6 && quarter + 1e-6 < $0.end
                }) else { continue }

                var direction = pattern.step(at: slot)
                // Always play when the chord changes (including a pushed chord on an "&"),
                // even if the pattern has a rest there: a strum, or the bass note when
                // fingerpicking.
                var added = false
                if direction == nil, entry.id != previousEntryID {
                    direction = pattern.isFingerpicking ? .bass : .down
                    added = true
                }
                previousEntryID = entry.id

                let onBeat = abs(offset - offset.rounded()) < 1e-6
                events.append(StrumEvent(time: countInDuration + plan.seconds(from: startQuarter, to: quarter,
                                                                              secondsPerQuarter: secondsPerQuarter),
                                         measureIndex: measure.index,
                                         slot: slot,
                                         quarter: quarter,
                                         onBeat: onBeat,
                                         direction: direction,
                                         isAddedForChordChange: added,
                                         gain: plan.volume(at: quarter),
                                         chord: entry.chord,
                                         entryID: entry.id))
            }
        }
        return events
    }

    /// One strum of one chord, left to ring. Used when you tap a chord.
    func renderStrum(shape: Chord, capo: Int, direction: StrumDirection = .down, bank: PluckBank) -> [Float] {
        let length = bank.duration + 6 * strumSpread
        var samples = [Float](repeating: 0, count: Int(length * sampleRate) + 1)
        addStrum(into: &samples, shape: shape, capo: capo, direction: direction,
                 onBeat: true, gain: 1, at: 0, mutedAt: length + 1, bank: bank)
        normalize(&samples)
        return samples
    }

    /// MIDI notes a guitarist would play for this shape, with the capo on. Slash chords
    /// get their bass note on a low string (D/F# puts F# on the low E string).
    static func playbackNotes(for shape: Chord, capo: Int) -> [Int] {
        var notes: [Int]
        if let voicing = GuitarVoicings.voicing(for: shape) {
            notes = voicing.midiNotes.map { $0 + capo }
        } else {
            // No diagram for this chord yet: use a simple close voicing.
            let root = 48 + shape.root.value + capo
            notes = [root - 12] + shape.quality.intervals.map { root + $0 }
        }

        if let bass = shape.bass, let lowest = notes.min() {
            let target = PitchClass(bass.value + capo).value
            let below = lowest - 1
            var bassNote = below - ((below - target) % 12 + 12) % 12
            if bassNote < 40 + capo { bassNote += 12 }
            notes = notes.filter { $0 > bassNote } + [bassNote]
        }
        return notes.sorted()
    }

    // MARK: - Mixing

    private func addStrum(into samples: inout [Float],
                          shape: Chord,
                          capo: Int,
                          direction: StrumDirection,
                          onBeat: Bool,
                          gain: Float,
                          at time: Double,
                          mutedAt cutTime: Double,
                          bank: PluckBank) {
        let allNotes = Self.playbackNotes(for: shape, capo: capo)
        // Low to high, except up-strums, which start from the high e.
        var notes = direction.noteIndices(count: allNotes.count).map { allNotes[$0] }
        let spread: Double
        let strength: Float
        switch direction {
        case .down:
            spread = strumSpread
            strength = 1.0
        case .up:
            // Up-strums are quicker and lighter, and usually only catch the top strings.
            notes.reverse()
            spread = strumSpread * 0.75
            strength = 0.62
        case .ghost:
            // A ghost strum just brushes the top three strings, quietly.
            spread = strumSpread * 0.6
            strength = 0.3
        case .mute:
            // A muted "chuck": a fast, damped sweep across all the strings.
            spread = strumSpread * 0.45
            strength = 0.8
        case .bass, .altBass:
            // The thumb: one string, a little firmer.
            spread = 0
            strength = 1.25
        case .string5, .string4, .string3, .string2, .string1:
            spread = 0
            strength = 1.1
        case .pinch:
            // Thumb and finger together.
            spread = 0
            strength = 1.15
        }

        let accent: Float = onBeat ? 1.0 : 0.86
        let velocity = level * strength * accent * gain * Float.random(in: 0.94...1.04)
        let releaseSamples = max(1, Int(releaseTime * sampleRate))
        let cut = Int(cutTime * sampleRate)
        // A slightly different take of each note every time, so strums never sound copied.
        let plucks = notes.map { bank.randomPluck(midi: $0) }
        let muteDecay = Float(1.0 / (0.022 * sampleRate))       // muted notes die in ~20 ms
        let muteLength = Int(0.12 * sampleRate)

        samples.withUnsafeMutableBufferPointer { out in
            guard let base = out.baseAddress else { return }
            for (stringIndex, pluck) in plucks.enumerated() {
                // Down-strums lean on the bass strings; the hand loses a little energy as it goes.
                let position = Float(stringIndex) / Float(max(1, plucks.count - 1))
                let stringGain: Float = direction == .down ? 1.0 - 0.15 * position : 1.0
                let humanize = Double.random(in: -0.002...0.002)
                let onset = Int((time + Double(stringIndex) * spread + humanize) * sampleRate)
                guard onset >= 0, onset < out.count else { continue }
                var length = min(pluck.count, out.count - onset, max(0, cut + releaseSamples - onset))
                if direction == .mute { length = min(length, muteLength) }
                guard length > 0 else { continue }
                var noteGain = velocity * stringGain

                pluck.withUnsafeBufferPointer { source in
                    guard let from = source.baseAddress else { return }
                    let to = base + onset
                    if direction == .mute {
                        // Short (≤ 0.12 s), so a plain loop is fine.
                        for j in 0..<length {
                            var g = noteGain * exp(-Float(j) * muteDecay)
                            let sinceCut = onset + j - cut
                            if sinceCut > 0 { g *= max(0, 1 - Float(sinceCut) / Float(releaseSamples)) }
                            to[j] += from[j] * g
                        }
                        return
                    }
                    // Full volume until the cut (vectorized), then a short fade-out.
                    let steady = min(length, max(0, cut - onset + 1))
                    if steady > 0 {
                        vDSP_vsma(from, 1, &noteGain, to, 1, to, 1, vDSP_Length(steady))
                    }
                    if steady < length {
                        for j in steady..<length {
                            let sinceCut = Float(onset + j - cut)
                            to[j] += from[j] * noteGain * max(0, 1 - sinceCut / Float(releaseSamples))
                        }
                    }
                }
            }
        }
    }

    private func addClick(into samples: inout [Float], at time: Double, accented: Bool) {
        let start = Int(time * sampleRate)
        let length = Int(0.03 * sampleRate)
        let frequency = accented ? 2000.0 : 1500.0
        for j in 0..<length where start + j < samples.count {
            let t = Double(j) / sampleRate
            samples[start + j] += Float(0.35 * sin(2 * .pi * frequency * t) * exp(-t * 120))
        }
    }

    private func normalize(_ samples: inout [Float]) {
        guard !samples.isEmpty else { return }
        var peak: Float = 0
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(samples.count))
        guard peak > 0.9 else { return }
        var scale = 0.9 / peak
        let count = vDSP_Length(samples.count)
        samples.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            vDSP_vsmul(base, 1, &scale, base, 1, count)
        }
    }
}
