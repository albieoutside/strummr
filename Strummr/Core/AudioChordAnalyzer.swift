//
//  AudioChordAnalyzer.swift
//  Strummr
//
//  Listens to a recording and writes out its chords.
//
//  Works on mono audio at 22,050 Hz (MediaAudioLoader gets it out of any audio or
//  video file). The steps:
//
//   1. Onset strength: how much the spectrum jumps every ~12 ms (strums, drums).
//   2. Tempo: the repeat time of those jumps, checked against half-notes and bars
//      so a strumming pattern that repeats every 3 eighths doesn't fool it.
//   3. Beats: a dynamic-programming beat tracker (Ellis 2007) lays a steady grid
//      of beats onto the strongest onsets.
//   4. Chroma: for every ~93 ms, how loud each of the 12 notes (C, C#, D…) is,
//      after correcting for a recording that's slightly sharp or flat.
//      A separate bass chroma (below 220 Hz) helps find the root.
//   5. Chords: the chroma is averaged per beat and matched against chord templates
//      that include each note's overtones (so C's overtone G or A's overtone E isn't
//      mistaken for an extra chord note). A hidden Markov model (Viterbi) keeps
//      chords from flickering.
//   6. Bars: 4/4, starting where the chord changes line up best.
//
//  Tested on synthesized songs (strummed guitar, then with bass and drums, then
//  with a melody on top): ~99% of beats correct without a melody, ~91% with one.
//  Tempo is right or exactly double/half.
//

import Accelerate
import Foundation

nonisolated struct AudioChordAnalyzer: Sendable {
    static let sampleRate = 22_050.0

    nonisolated enum AnalysisError: LocalizedError {
        case tooShort
        case noChords

        var errorDescription: String? {
            switch self {
            case .tooShort: "That recording is too short. Strummr needs at least a few seconds of music."
            case .noChords: "Strummr couldn’t hear any chords in that recording."
            }
        }
    }

    /// The chord on one beat: root 0–11 and a template index (see `qualities`).
    nonisolated struct Label: Hashable, Sendable {
        var root: Int
        var quality: Int
    }

    /// What was heard, beat by beat (used to build the chart, and by the tests).
    nonisolated struct Detection: Sendable {
        var bpm: Double
        /// Seconds from the start of the recording.
        var beatTimes: [Double]
        /// nil = no chord (silence).
        var labels: [Label?]
        /// How well each beat's chord matched (0–1).
        var scores: [Double]
        /// First downbeat: beats `phase`, `phase + 4`, … start bars.
        var phase: Int
        /// How far the recording is from concert pitch, in semitones.
        var tuning: Double
        /// Chroma per beat, for key detection.
        var beatChroma: [[Double]]
        /// Strummed, fingerpicked or one strum per chord (nil = not enough to tell).
        var style: PlayingStyle? = nil
    }

    // Chord types it listens for. Index = `Label.quality`.
    static let qualities: [(quality: ChordQuality, intervals: [Int])] = [
        (.major, [0, 4, 7]), (.minor, [0, 3, 7]), (.dominant7, [0, 4, 7, 10]), (.minor7, [0, 3, 7, 10]),
    ]

    // Tuned on the synthetic test songs (see the Python prototype).
    var stayProbability = 0.85
    var temperature = 0.05
    var bassWeight = 0.5
    var seventhPenalty = 0.03
    var noChordScore = 0.45

    init() {}

    // MARK: - Whole pipeline

    func analyze(samples: [Float], title: String) throws -> ChordChart {
        try chart(from: detect(samples: samples), title: title)
    }

    func detect(samples: [Float]) throws -> Detection {
        let sr = Self.sampleRate
        guard Double(samples.count) >= 4 * sr else { throw AnalysisError.tooShort }

        let envelope = try Self.onsetEnvelope(samples)
        let fps = sr / Double(Self.onsetHop)
        let period = Self.estimatePeriod(envelope, fps: fps)
        let beatFrames = try Self.trackBeats(envelope, period: period)
        var beatTimes = beatFrames.map { (Double($0 * Self.onsetHop) + Double(Self.onsetSize) / 2) / sr }
        guard beatTimes.count >= 4 else { throw AnalysisError.noChords }

        let chroma = try Self.chromaFrames(samples)
        let synced = Self.beatSync(chroma, beatTimes: beatTimes)
        var (labels, scores) = decode(synced)

        // A chord that lasts a single beat between two others is almost always a mistake.
        if labels.count > 2 {
            for j in 1..<(labels.count - 1) where labels[j] != labels[j - 1] && labels[j] != labels[j + 1] {
                labels[j] = labels[j - 1]
            }
        }

        var bpm = 60 * fps / period
        var beatChroma = synced.chroma
        // Double-time check: a fast tempo where chords never last less than two bars
        // is really half as fast.
        let runs = Self.runLengths(labels)
        if bpm > 120, !runs.isEmpty, Self.median(runs.map(Double.init)) >= 8 {
            let parity = (0...1).max { a, b in
                Self.changes(in: labels, every: 2, phase: a) < Self.changes(in: labels, every: 2, phase: b)
            } ?? 0
            let keep = Array(stride(from: parity, to: labels.count, by: 2))
            beatTimes = keep.map { beatTimes[$0] }
            labels = keep.map { labels[$0] }
            scores = keep.map { scores[$0] }
            beatChroma = keep.map { beatChroma[$0] }
            bpm /= 2
        }

        let style = try Self.playingStyle(samples: samples, envelope: envelope, beatTimes: beatTimes)
        return Detection(bpm: bpm,
                         beatTimes: beatTimes,
                         labels: labels,
                         scores: scores,
                         phase: Self.downbeatPhase(labels),
                         tuning: chroma.tuning,
                         beatChroma: beatChroma,
                         style: style)
    }

    // MARK: - 1. Onset strength

    static let onsetSize = 1024
    static let onsetHop = 256

    static func onsetEnvelope(_ samples: [Float]) throws -> [Float] {
        let spectrum = Spectrum(size: onsetSize)
        let bins = onsetSize / 2 + 1
        let frames = 1 + max(0, (samples.count - onsetSize) / onsetHop)
        var magnitudes = [Float](repeating: 0, count: bins)
        var previous = [Float](repeating: 0, count: bins)
        var flux = [Float](repeating: 0, count: frames)
        let scale = Float(1000) / Float(onsetSize / 4)

        for frame in 0..<frames {
            if frame % 2048 == 0, Task.isCancelled { throw CancellationError() }
            spectrum.magnitudes(of: samples, start: frame * onsetHop, into: &magnitudes)
            var sum: Float = 0
            for k in 0..<bins {
                let value = log1p(scale * magnitudes[k])
                if frame > 0 {
                    let rise = value - previous[k]
                    if rise > 0 { sum += rise }
                }
                previous[k] = value
            }
            flux[frame] = sum
        }

        // Remove the slow trend (mean over ~0.5 s), keep only the jumps, and normalize.
        let width = 43, half = width / 2
        var running: Float = 0
        var detrended = [Float](repeating: 0, count: frames)
        for i in 0..<min(half, frames) { running += flux[i] }
        for i in 0..<frames {
            let enter = i + half
            if enter < frames { running += flux[enter] }
            let leave = i - half - 1
            if leave >= 0 { running -= flux[leave] }
            detrended[i] = max(0, flux[i] - running / Float(width))
        }
        let mean = detrended.reduce(0, +) / Float(max(1, frames))
        let variance = detrended.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(max(1, frames))
        let deviation = variance.squareRoot() + 1e-9
        return detrended.map { $0 / deviation }
    }

    // MARK: - 2. Tempo

    /// Beat period in onset frames.
    static func estimatePeriod(_ envelope: [Float], fps: Double) -> Double {
        let n = envelope.count
        // Smooth a little so onsets that fall between frames still line up.
        let kernel = (-4...4).map { exp(-0.5 * pow(Double($0) / 1.5, 2)) }
        let kernelSum = kernel.reduce(0, +)
        var smooth = [Float](repeating: 0, count: n)
        for i in 0..<n {
            var sum = 0.0
            for (offset, weight) in zip(-4...4, kernel) {
                let j = i + offset
                if j >= 0, j < n { sum += Double(envelope[j]) * weight }
            }
            smooth[i] = Float(sum / kernelSum)
        }

        func autocorrelation(_ lag: Int) -> Double {
            guard lag > 0, lag < n - 1 else { return 0 }
            var result: Float = 0
            smooth.withUnsafeBufferPointer { p in
                vDSP_dotpr(p.baseAddress!, 1, p.baseAddress! + lag, 1, &result, vDSP_Length(n - lag))
            }
            return Double(result) / Double(n - lag)
        }

        let minLag = Int(fps * 60 / 200)
        let maxLag = Int(fps * 60 / 50)
        var scores: [Double] = []
        for lag in minLag...maxLag {
            let bpm = 60 * fps / Double(lag)
            let prior = exp(-0.5 * pow(log2(bpm / 105), 2))
            scores.append(prior * (autocorrelation(lag) + autocorrelation(2 * lag) + 0.5 * autocorrelation(4 * lag)))
        }
        guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }) else { return fps / 2 }
        var period = Double(minLag + best)
        if best > 0, best < scores.count - 1 {
            let a = scores[best - 1], b = scores[best], c = scores[best + 1]
            let curve = a - 2 * b + c
            if curve != 0 { period += 0.5 * (a - c) / curve }
        }
        return period
    }

    // MARK: - 3. Beats

    /// Onset-frame index of every beat.
    static func trackBeats(_ envelope: [Float], period: Double, tightness: Double = 100) throws -> [Int] {
        let n = envelope.count
        guard n > 0, period > 1 else { return [] }
        let low = max(1, Int((period / 2).rounded()))
        let high = max(low, Int((2 * period).rounded()))
        // Penalty for a gap of d frames between beats, vs. the ideal period.
        let penalty = (0...high).map { d in d == 0 ? 0 : tightness * pow(log(Double(d) / period), 2) }

        var score = envelope.map(Double.init)
        var back = [Int](repeating: -1, count: n)
        for t in 0..<n {
            if t % 4096 == 0, Task.isCancelled { throw CancellationError() }
            let latest = t - low
            guard latest >= 0 else { continue }
            let earliest = max(t - high, 0)
            var best = -Double.infinity
            var bestPrevious = -1
            for previous in earliest...latest {
                let candidate = score[previous] - penalty[t - previous]
                if candidate > best {
                    best = candidate
                    bestPrevious = previous
                }
            }
            if best > 0 {
                score[t] = Double(envelope[t]) + best
                back[t] = bestPrevious
            }
        }

        let tailStart = max(0, n - Int(period))
        guard var t = (tailStart..<n).max(by: { score[$0] < score[$1] }) else { return [] }
        var beats: [Int] = []
        while t >= 0 {
            beats.append(t)
            t = back[t]
        }
        return beats.reversed()
    }

    // MARK: - 4. Chroma

    static let chromaSize = 8192
    static let chromaHop = 2048
    static let lowestFrequency = 60.0
    static let highestFrequency = 2100.0
    static let bassCeiling = 220.0

    nonisolated struct Chroma: Sendable {
        var notes: [[Double]]      // frames × 12
        var bass: [[Double]]       // frames × 12
        var energy: [Double]
        var tuning: Double

        var frameCount: Int { notes.count }
        static func frameTime(_ index: Int) -> Double {
            (Double(index * AudioChordAnalyzer.chromaHop) + Double(AudioChordAnalyzer.chromaSize) / 2)
                / AudioChordAnalyzer.sampleRate
        }
    }

    static func chromaFrames(_ samples: [Float]) throws -> Chroma {
        let spectrum = Spectrum(size: chromaSize)
        let bins = chromaSize / 2 + 1
        let binHz = sampleRate / Double(chromaSize)
        let frames = 1 + max(0, (samples.count - chromaSize) / chromaHop)
        var magnitudes = [Float](repeating: 0, count: bins)

        // Spectral peaks (frequency, magnitude) per frame, and each frame's total energy.
        var peaks: [[(frequency: Double, magnitude: Double)]] = []
        peaks.reserveCapacity(frames)
        var energy = [Double](repeating: 0, count: frames)
        for frame in 0..<frames {
            if frame % 256 == 0, Task.isCancelled { throw CancellationError() }
            spectrum.magnitudes(of: samples, start: frame * chromaHop, into: &magnitudes)
            var total: Float = 0
            vDSP_sve(magnitudes, 1, &total, vDSP_Length(bins))
            energy[frame] = Double(total)
            var top: Float = 0
            vDSP_maxv(magnitudes, 1, &top, vDSP_Length(bins))
            let threshold = 0.01 * top
            var found: [(frequency: Double, magnitude: Double)] = []
            for k in 1..<(bins - 1) {
                let m = magnitudes[k]
                guard m > threshold, m > magnitudes[k - 1], m >= magnitudes[k + 1] else { continue }
                // Parabolic interpolation (on log magnitude) for the exact frequency.
                let a = log(Double(magnitudes[k - 1]) + 1e-12)
                let b = log(Double(m) + 1e-12)
                let c = log(Double(magnitudes[k + 1]) + 1e-12)
                let curve = a - 2 * b + c
                let offset = curve != 0 ? 0.5 * (a - c) / curve : 0
                let frequency = (Double(k) + offset) * binHz
                if frequency >= lowestFrequency, frequency <= highestFrequency {
                    found.append((frequency, Double(m)))
                }
            }
            peaks.append(found)
        }

        // Tuning: how far the peaks sit from equal temperament on average (circular mean).
        var sinSum = 0.0, cosSum = 0.0
        for frame in peaks {
            for peak in frame {
                let semitones = 12 * log2(peak.frequency / 440)
                let angle = 2 * Double.pi * (semitones - semitones.rounded())
                let weight = log1p(peak.magnitude)
                sinSum += weight * sin(angle)
                cosSum += weight * cos(angle)
            }
        }
        let tuning = (sinSum == 0 && cosSum == 0) ? 0 : atan2(sinSum, cosSum) / (2 * Double.pi)

        var notes = [[Double]](repeating: [Double](repeating: 0, count: 12), count: frames)
        var bass = notes
        for (frame, found) in peaks.enumerated() {
            guard let loudest = found.map({ $0.magnitude }).max(), loudest > 0 else { continue }
            for peak in found {
                let midi = 69 + 12 * log2(peak.frequency / 440) - tuning
                let nearest = midi.rounded()
                let closeness = min(1, max(0, 1 - abs(midi - nearest) / 0.4))
                let weight = (peak.magnitude / (loudest + 1e-12)).squareRoot() * closeness
                guard weight > 0 else { continue }
                let pitchClass = ((Int(nearest) % 12) + 12) % 12
                notes[frame][pitchClass] += weight
                if peak.frequency <= bassCeiling { bass[frame][pitchClass] += weight }
            }
        }
        return Chroma(notes: notes, bass: bass, energy: energy, tuning: tuning)
    }

    // MARK: - 5. Chords

    nonisolated struct BeatChroma: Sendable {
        var chroma: [[Double]]
        var bass: [[Double]]
        var energy: [Double]
    }

    /// Averages the chroma frames that fall within each beat.
    static func beatSync(_ chroma: Chroma, beatTimes: [Double]) -> BeatChroma {
        let gaps = zip(beatTimes.dropFirst(), beatTimes).map { $0 - $1 }
        let typicalGap = gaps.isEmpty ? 0.5 : median(gaps)
        let times = (0..<chroma.frameCount).map(Chroma.frameTime)
        var result = BeatChroma(chroma: [], bass: [], energy: [])
        for (j, start) in beatTimes.enumerated() {
            let end = j + 1 < beatTimes.count ? beatTimes[j + 1] : start + typicalGap
            var selected = times.indices.filter { times[$0] >= start && times[$0] < end }
            if selected.isEmpty, let nearest = times.indices.min(by: {
                abs(times[$0] - (start + end) / 2) < abs(times[$1] - (start + end) / 2)
            }) {
                selected = [nearest]
            }
            let count = Double(max(1, selected.count))
            var notes = [Double](repeating: 0, count: 12)
            var bass = [Double](repeating: 0, count: 12)
            var energy = 0.0
            for i in selected {
                for pc in 0..<12 {
                    notes[pc] += chroma.notes[i][pc] / count
                    bass[pc] += chroma.bass[i][pc] / count
                }
                energy += chroma.energy[i] / count
            }
            result.chroma.append(notes)
            result.bass.append(bass)
            result.energy.append(energy)
        }
        return result
    }

    /// Chord templates with overtones: (semitones above the note, loudness).
    static let harmonics: [(Int, Double)] = [(0, 1.0), (12, 0.5), (19, 0.35), (24, 0.25), (28, 0.18)]

    /// One zero-mean, unit-length template per label, in `allLabels` order.
    static let templates: [[Double]] = allLabels.map { label in
        var vector = [Double](repeating: 0, count: 12)
        for (k, interval) in qualities[label.quality].intervals.enumerated() {
            let noteWeight = k < 3 ? 1.0 : 0.8
            for (overtone, weight) in harmonics {
                vector[(label.root + interval + overtone) % 12] += noteWeight * weight
            }
        }
        return unitCentered(vector)
    }

    static let allLabels: [Label] = qualities.indices.flatMap { quality in
        (0..<12).map { Label(root: $0, quality: quality) }
    }

    static func unitCentered(_ vector: [Double]) -> [Double] {
        let mean = vector.reduce(0, +) / Double(vector.count)
        let centered = vector.map { $0 - mean }
        let length = centered.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return length > 0 ? centered.map { $0 / length } : centered
    }

    /// Viterbi decoding of the chord on each beat.
    func decode(_ beats: BeatChroma) -> (labels: [Label?], scores: [Double]) {
        let labels = Self.allLabels
        let templates = Self.templates
        let n = beats.chroma.count
        let states = labels.count + 1             // last state = no chord
        guard n > 0 else { return ([], []) }

        let audible = beats.energy.filter { $0 > 0 }
        let quietLevel = audible.isEmpty ? Double.infinity : 0.05 * Self.median(audible)

        var emissions = [[Double]](repeating: [Double](repeating: 0, count: states), count: n)
        var rawScores = emissions
        for j in 0..<n {
            let chroma = Self.unitCentered(beats.chroma[j])
            let bassTotal = beats.bass[j].reduce(0, +)
            let bass = bassTotal > 0 ? beats.bass[j].map { $0 / bassTotal } : beats.bass[j]
            for (i, label) in labels.enumerated() {
                var score = zip(templates[i], chroma).reduce(0) { $0 + $1.0 * $1.1 }
                rawScores[j][i] = score
                score += bassWeight * bass[label.root]
                if label.quality >= 2 { score -= seventhPenalty }
                emissions[j][i] = score / temperature
            }
            let quiet = beats.energy[j] < quietLevel
            emissions[j][states - 1] = (quiet ? 2.0 : noChordScore) / temperature
        }

        let stay = log(stayProbability)
        let move = log((1 - stayProbability) / Double(states - 1))
        var best = emissions[0]
        var from = [[Int]](repeating: [Int](repeating: 0, count: states), count: n)
        for j in 1..<n {
            let previousBest = best.indices.max { best[$0] < best[$1] } ?? 0
            let moveScore = best[previousBest] + move
            var next = [Double](repeating: 0, count: states)
            for k in 0..<states {
                let stayScore = best[k] + stay
                if stayScore >= moveScore {
                    next[k] = stayScore + emissions[j][k]
                    from[j][k] = k
                } else {
                    next[k] = moveScore + emissions[j][k]
                    from[j][k] = previousBest
                }
            }
            best = next
        }

        var state = best.indices.max { best[$0] < best[$1] } ?? 0
        var path = [Int](repeating: 0, count: n)
        for j in stride(from: n - 1, through: 0, by: -1) {
            path[j] = state
            state = from[j][state]
        }
        let result = path.map { $0 < labels.count ? labels[$0] : nil }
        let scores = path.enumerated().map { j, s in s < labels.count ? max(0, rawScores[j][s]) : 0 }
        return (result, scores)
    }

    // MARK: - 6. Bars and the chart

    static func changes(in labels: [Label?], every period: Int, phase: Int) -> Int {
        guard labels.count > 1 else { return 0 }
        return (1..<labels.count).filter { j in
            labels[j] != labels[j - 1] && ((j - phase) % period + period) % period == 0
        }.count
    }

    /// Which beat (0–3) starts the bars: where the most chord changes land.
    static func downbeatPhase(_ labels: [Label?]) -> Int {
        let total = changes(in: labels, every: 1, phase: 0)
        var bestPhase = 0
        var bestScore = -Double.infinity
        for phase in 0..<4 {
            let hits = changes(in: labels, every: 4, phase: phase)
            let score = Double(hits) - 0.25 * Double(total - hits)
            if score > bestScore {
                bestScore = score
                bestPhase = phase
            }
        }
        return bestPhase
    }

    /// Lengths of each chord run, leaving out the last (unfinished) one.
    static func runLengths(_ labels: [Label?]) -> [Int] {
        guard !labels.isEmpty else { return [] }
        var runs: [Int] = []
        var length = 1
        for j in 1..<labels.count {
            if labels[j] == labels[j - 1] {
                length += 1
            } else {
                runs.append(length)
                length = 1
            }
        }
        return runs.isEmpty ? [length] : runs
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// Turns beat-by-beat chords into a 4/4 chart: one quarter note per beat.
    func chart(from detection: Detection, title: String) throws -> ChordChart {
        let labels = detection.labels
        guard let first = labels.firstIndex(where: { $0 != nil }),
              let last = labels.lastIndex(where: { $0 != nil }) else { throw AnalysisError.noChords }

        // Start on the downbeat at or before the first chord (drop a short pickup if needed).
        var start = first - (((first - detection.phase) % 4) + 4) % 4
        if start < 0 { start += 4 }
        guard start <= last else { throw AnalysisError.noChords }

        // Fill silent beats inside the song with the chord before them.
        var filled: [Label] = []
        var scores: [Double] = []
        var current = labels[first]!
        for j in start...last {
            if let label = labels[j], j >= first { current = label }
            filled.append(current)
            scores.append(detection.scores[j])
        }

        var entries: [ChordChart.Entry] = []
        var runStart = 0
        for j in 1...filled.count {
            guard j == filled.count || filled[j] != filled[runStart] else { continue }
            let label = filled[runStart]
            let chord = Chord(root: PitchClass(label.root), quality: Self.qualities[label.quality].quality)
            let position = Double(runStart)
            let confidence = scores[runStart..<j].reduce(0, +) / Double(j - runStart)
            entries.append(ChordChart.Entry(id: entries.count,
                                            start: position,
                                            duration: Double(j - runStart),
                                            chord: chord,
                                            measureIndex: runStart / 4,
                                            beatInMeasure: Double(runStart % 4) + 1,
                                            confidence: confidence))
            runStart = j
        }

        let barCount = (filled.count + 3) / 4
        let measures = (0..<barCount).map {
            Measure(index: $0, start: Double($0) * 4, length: 4, beats: 4, beatType: 4)
        }

        // Key: the summed chroma of the song against the major/minor key profiles.
        var total = [Double](repeating: 0, count: 12)
        for j in start...last where j < detection.beatChroma.count {
            for pc in 0..<12 { total[pc] += detection.beatChroma[j][pc] }
        }
        var key = MusicalKey(tonic: PitchClass(0), isMinor: false)
        var bestCorrelation = -Double.infinity
        for tonic in 0..<12 {
            for isMinor in [false, true] {
                let candidate = MusicalKey(tonic: PitchClass(tonic), isMinor: isMinor)
                let correlation = KeyDetector.correlation(total, KeyDetector.profile(for: candidate))
                if correlation > bestCorrelation {
                    bestCorrelation = correlation
                    key = candidate
                }
            }
        }

        var chart = ChordChart(title: title,
                               key: key,
                               tempo: (detection.bpm * 10).rounded() / 10,
                               measures: measures,
                               entries: entries,
                               source: .recording)
        chart.playingStyle = detection.style
        return chart
    }

    // MARK: - 7. Playing style

    /// The style's measurements (exposed for tests).
    nonisolated struct StyleFeatures: Sendable {
        /// Onsets with at least one new note, per beat.
        var tonalRate: Double
        /// Of those, the share that start two or more notes at once.
        var multiShare: Double
        /// Onsets that start three or more notes (a strum), per beat.
        var chordRate: Double
        /// Onsets that start exactly one note (a picked string or a sung note), per beat.
        var pickRate: Double
        var onsets: Int

        /// A small decision tree, fitted on synthetic songs (strummed in three patterns,
        /// Travis and arpeggio picking, one strum per chord; each alone and with drums,
        /// bass and a melody). About 94% right on songs it wasn't fitted on.
        var style: PlayingStyle? {
            guard onsets >= 8 else { return nil }
            if multiShare <= 0.66 {
                // Mostly one new note at a time.
                if tonalRate > 1.68 { return .fingerpicked }
                return chordRate <= 0.22 ? .fingerpicked : .singleStrums
            }
            if chordRate <= 0.60 { return multiShare > 0.82 ? .singleStrums : .strummed }
            return pickRate > 0.54 ? .fingerpicked : .strummed
        }
    }

    static let styleSize = 4096

    /// Strummed, fingerpicked, or one strum per chord. At every onset it counts how many
    /// new notes start: a strum starts most of the chord at once, a picked string starts
    /// one, and one strum per chord means few onsets at all.
    static func playingStyle(samples: [Float], envelope: [Float], beatTimes: [Double]) throws -> PlayingStyle? {
        try styleFeatures(samples: samples, envelope: envelope, beatTimes: beatTimes).style
    }

    static func styleFeatures(samples: [Float], envelope: [Float], beatTimes: [Double]) throws -> StyleFeatures {
        let empty = StyleFeatures(tonalRate: 0, multiShare: 0, chordRate: 0, pickRate: 0, onsets: 0)
        guard let firstBeat = beatTimes.first, let lastBeat = beatTimes.last, envelope.count > 2 else { return empty }
        let sr = sampleRate

        // Onsets: peaks of the onset envelope, at least 60 ms apart.
        let sortedEnvelope = envelope.sorted()
        let middle = sortedEnvelope.count / 2
        let median = sortedEnvelope.count % 2 == 0
            ? (sortedEnvelope[middle - 1] + sortedEnvelope[middle]) / 2 : sortedEnvelope[middle]
        let mean = envelope.reduce(0, +) / Float(envelope.count)
        let deviation = (envelope.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(envelope.count)).squareRoot()
        let threshold = median + 0.5 * deviation
        let gap = Int(0.06 * sr / Double(onsetHop))
        var peaks: [Int] = []
        for t in 1..<(envelope.count - 1)
        where envelope[t] >= threshold && envelope[t] >= envelope[t - 1] && envelope[t] > envelope[t + 1] {
            if let last = peaks.last, t - last < gap {
                if envelope[t] > envelope[last] { peaks[peaks.count - 1] = t }
                continue
            }
            peaks.append(t)
        }

        let size = styleSize, hop = onsetHop
        let spectrum = Spectrum(size: size)
        var after = [Float](repeating: 0, count: size / 2 + 1)
        var before = [Float](repeating: 0, count: size / 2 + 1)
        var counts: [Int] = []
        for (n, peak) in peaks.enumerated() {
            if n % 256 == 0, Task.isCancelled { throw CancellationError() }
            let time = (Double(peak * onsetHop) + Double(onsetSize) / 2) / sr
            guard time >= firstBeat - 0.05, time <= lastBeat else { continue }
            // The long frame centred on the onset, then one a little after it and one before.
            let frame = Int(((time * sr - Double(size) / 2) / Double(hop)).rounded()) + 2
            guard frame - 6 >= 0 else { continue }
            let afterStart = (frame + 2) * hop
            guard afterStart + size <= samples.count else { continue }
            spectrum.magnitudes(of: samples, start: afterStart, into: &after)
            spectrum.magnitudes(of: samples, start: (frame - 6) * hop, into: &before)
            counts.append(newNotes(after: after, before: before, size: size))
        }

        let beats = Double(max(1, beatTimes.count - 1))
        let tonal = counts.filter { $0 >= 1 }.count
        let multi = counts.filter { $0 >= 2 }.count
        return StyleFeatures(tonalRate: Double(tonal) / beats,
                             multiShare: Double(multi) / Double(max(1, tonal)),
                             chordRate: Double(counts.filter { $0 >= 3 }.count) / beats,
                             pickRate: Double(counts.filter { $0 == 1 }.count) / beats,
                             onsets: tonal)
    }

    /// How many notes start between two spectra: peaks (70–2100 Hz) at least twice as
    /// loud as before and at least a tenth of the loudest peak, not counting overtones
    /// of a lower new note.
    static func newNotes(after: [Float], before: [Float], size: Int) -> Int {
        let binHz = sampleRate / Double(size)
        let low = Int(70 / binHz), high = Int(2100 / binHz)
        guard low >= 2, high + 1 < after.count else { return 0 }
        var loudest: Float = 0
        for k in low..<high { loudest = max(loudest, after[k]) }
        guard loudest > 0 else { return 0 }

        var found: [(frequency: Double, magnitude: Float)] = []
        var strongest: Float = 0          // loudest peak, new or not
        for k in low..<(high + 1) where after[k] > after[k - 1] && after[k] >= after[k + 1] && after[k] > 0.02 * loudest {
            strongest = max(strongest, after[k])
            let level = max(before[k - 1], before[k], before[k + 1])
            guard after[k] > 2 * level + 1e-9 else { continue }
            // Exact frequency from the peak's shape (parabola through the log magnitudes).
            let a = log(Double(after[k - 1]) + 1e-12), b = log(Double(after[k]) + 1e-12), c = log(Double(after[k + 1]) + 1e-12)
            let curve = a - 2 * b + c
            let offset = curve != 0 ? 0.5 * (a - c) / curve : 0
            found.append((frequency: (Double(k) + offset) * binHz, magnitude: after[k]))
        }
        guard !found.isEmpty else { return 0 }
        let new = found.filter { $0.magnitude >= 0.1 * strongest }.map { $0.frequency }.sorted()

        var fundamentals: [Double] = []
        for frequency in new {
            let isOvertone = fundamentals.contains { base in
                let ratio = frequency / base
                let harmonic = ratio.rounded()
                return harmonic >= 2 && abs(ratio - harmonic) < 0.03 * harmonic
            }
            if !isOvertone { fundamentals.append(frequency) }
        }
        return fundamentals.count
    }
}

// MARK: - FFT

/// Magnitude spectrum of one Hann-windowed frame, using Accelerate.
nonisolated final class Spectrum {
    let size: Int
    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private let window: [Float]
    private var frame: [Float]
    private var real: [Float]
    private var imag: [Float]

    init(size: Int) {
        self.size = size
        log2n = vDSP_Length(Int(log2(Double(size)).rounded()))
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = (0..<size).map { 0.5 - 0.5 * cos(2 * Float.pi * Float($0) / Float(size - 1)) }
        frame = [Float](repeating: 0, count: size)
        real = [Float](repeating: 0, count: size / 2)
        imag = [Float](repeating: 0, count: size / 2)
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    /// Fills `out` (size/2 + 1 values) with |FFT| of the frame starting at `start`
    /// (zero-padded past the end), scaled like numpy's `abs(rfft(...))`.
    func magnitudes(of samples: [Float], start: Int, into out: inout [Float]) {
        let half = size / 2
        let available = max(0, min(size, samples.count - start))
        if available == size {
            samples.withUnsafeBufferPointer { source in
                vDSP_vmul(source.baseAddress! + start, 1, window, 1, &frame, 1, vDSP_Length(size))
            }
        } else {
            for i in 0..<size {
                frame[i] = i < available ? samples[start + i] * window[i] : 0
            }
        }

        frame.withUnsafeBufferPointer { framePointer in
            real.withUnsafeMutableBufferPointer { realPointer in
                imag.withUnsafeMutableBufferPointer { imagPointer in
                    var split = DSPSplitComplex(realp: realPointer.baseAddress!, imagp: imagPointer.baseAddress!)
                    framePointer.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
                        vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(half))
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    // zrip packs DC in realp[0] and Nyquist in imagp[0]; everything is scaled by 2.
                    let nyquist = abs(imagPointer[0]) / 2
                    let dc = abs(realPointer[0]) / 2
                    out.withUnsafeMutableBufferPointer { result in
                        vDSP_zvabs(&split, 1, result.baseAddress!, 1, vDSP_Length(half))
                        var scale: Float = 0.5
                        vDSP_vsmul(result.baseAddress!, 1, &scale, result.baseAddress!, 1, vDSP_Length(half))
                        result[0] = dc
                        result[half] = nyquist
                    }
                }
            }
        }
    }
}
