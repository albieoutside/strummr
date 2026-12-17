//
//  ChordAnalyzer.swift
//  Strummr
//
//  Turns a whole `Song` into a `ChordChart`.
//
//  If the score already has chord symbols printed in it, those are used.
//  Otherwise each measure is analyzed as one window. When no single chord
//  explains the measure well, it's split in half (down to single beats)
//  and the split is kept only if it explains the music clearly better.
//

import Foundation

nonisolated struct ChordChart: Codable, Sendable {
    nonisolated struct Entry: Hashable, Codable, Sendable, Identifiable {
        var id: Int
        var start: Double
        var duration: Double
        var chord: Chord
        var measureIndex: Int
        /// 1-based beat inside the measure where the chord starts.
        var beatInMeasure: Double
        /// Detector score (written chords get 1.0).
        var confidence: Double

        var end: Double { start + duration }
    }

    nonisolated enum Source: String, Codable, Sendable {
        case writtenInScore
        case detected
        case userSong
        /// Heard in an audio or video recording (see AudioChordAnalyzer).
        case recording
    }

    var title: String
    var key: MusicalKey
    var tempo: Double
    var measures: [Measure]
    var entries: [Entry]
    var source: Source
    /// How a recording sounds like it's played (recordings only).
    var playingStyle: PlayingStyle? = nil

    var prefersFlats: Bool { key.prefersFlats }

    /// Chords sounding in a measure, in order (a chord held over from the previous measure is included).
    func entries(inMeasure index: Int) -> [Entry] {
        guard measures.indices.contains(index) else { return [] }
        let measure = measures[index]
        return entries.filter { $0.start < measure.end - 1e-6 && $0.end > measure.start + 1e-6 }
    }

    /// Each distinct chord once, in the order it first appears.
    var uniqueChords: [Chord] {
        var seen = Set<Chord>()
        return entries.map(\.chord).filter { seen.insert($0).inserted }
    }

    func transposed(by semitones: Int) -> ChordChart {
        var copy = self
        copy.key.tonic = key.tonic.transposed(by: semitones)
        for i in copy.entries.indices {
            copy.entries[i].chord = entries[i].chord.transposed(by: semitones)
        }
        return copy
    }

    /// Beginner version: no 7ths, 6ths or slash chords.
    func simplified() -> ChordChart {
        var copy = self
        var merged: [Entry] = []
        for var entry in entries {
            entry.chord = entry.chord.simplified
            if let last = merged.last, last.chord == entry.chord {
                merged[merged.count - 1].duration = entry.end - last.start
            } else {
                entry.id = merged.count
                merged.append(entry)
            }
        }
        copy.entries = merged
        return copy
    }
}

nonisolated struct ChordAnalyzer: Sendable {
    var detector = ChordDetector()
    /// Use chord symbols printed in the score when there are any.
    var useWrittenChords = true
    /// Measures scoring below this get a second look, split in half.
    var splitThreshold = 0.95
    /// A split must beat the whole-measure score by at least this much.
    var minimumSplitGain = 0.05
    /// Notes that start right on a beat count a bit more than passing notes.
    var onBeatWeight = 1.25

    init() {}

    func analyze(_ song: Song) -> ChordChart {
        let key = KeyDetector.detect(in: song)

        var segments: [Segment] = []
        let source: ChordChart.Source
        if useWrittenChords, !song.writtenChords.isEmpty {
            source = .writtenInScore
            for (i, written) in song.writtenChords.enumerated() {
                let end = i + 1 < song.writtenChords.count ? song.writtenChords[i + 1].start : song.length
                segments.append(Segment(start: written.start,
                                        duration: max(0, end - written.start),
                                        chord: written.chord,
                                        score: 1.0))
            }
        } else {
            source = .detected
            for measure in song.measures {
                let notesHere = song.notes.filter { $0.start < measure.end && $0.end > measure.start }
                segments += analyzeWindow(notes: notesHere,
                                          start: measure.start,
                                          beats: measure.beats,
                                          beatLength: measure.beatLength)
            }
        }

        // Join repeats of the same chord, then let each chord last until the next one.
        var merged: [Segment] = []
        for segment in segments {
            if let last = merged.last, last.chord == segment.chord {
                merged[merged.count - 1].score = min(last.score, segment.score)
            } else {
                merged.append(segment)
            }
        }
        let songEnd = max(song.length, merged.last.map { $0.start + $0.duration } ?? 0)

        var entries: [ChordChart.Entry] = []
        for (i, segment) in merged.enumerated() {
            let end = i + 1 < merged.count ? merged[i + 1].start : songEnd
            let measureIndex = song.measureIndex(at: segment.start)
            let measure = song.measures.indices.contains(measureIndex) ? song.measures[measureIndex] : nil
            let beat = measure.map { (segment.start - $0.start) / $0.beatLength + 1 } ?? 1
            entries.append(ChordChart.Entry(id: i,
                                            start: segment.start,
                                            duration: end - segment.start,
                                            chord: segment.chord,
                                            measureIndex: measureIndex,
                                            beatInMeasure: beat,
                                            confidence: segment.score))
        }

        return ChordChart(title: song.title,
                          key: key,
                          tempo: song.tempo,
                          measures: song.measures,
                          entries: entries,
                          source: source)
    }

    // MARK: - Windows

    nonisolated private struct Segment {
        var start: Double
        var duration: Double
        var chord: Chord
        var score: Double
    }

    private func analyzeWindow(notes: [Note], start: Double, beats: Int, beatLength: Double) -> [Segment] {
        let end = start + Double(beats) * beatLength
        let (chroma, bass) = profile(notes: notes, from: start, to: end, beatLength: beatLength)
        guard let detection = detector.detect(chroma: chroma, bass: bass) else { return [] }

        let whole = [Segment(start: start, duration: end - start, chord: detection.chord, score: detection.score)]
        guard detection.score < splitThreshold, beats > 1 else { return whole }

        let firstHalf = (beats + 1) / 2
        let parts = analyzeWindow(notes: notes, start: start, beats: firstHalf, beatLength: beatLength)
            + analyzeWindow(notes: notes,
                            start: start + Double(firstHalf) * beatLength,
                            beats: beats - firstHalf,
                            beatLength: beatLength)

        guard Set(parts.map(\.chord)).count > 1 else { return whole }
        let totalDuration = parts.reduce(0) { $0 + $1.duration }
        guard totalDuration > 0 else { return whole }
        let averageScore = parts.reduce(0) { $0 + $1.score * $1.duration } / totalDuration
        return averageScore > detection.score + minimumSplitGain ? parts : whole
    }

    /// Duration-weighted pitch-class profile and bass note for one time window.
    private func profile(notes: [Note], from start: Double, to end: Double, beatLength: Double)
        -> (chroma: [Double], bass: PitchClass?) {
        var chroma = Array(repeating: 0.0, count: 12)
        var sounding: [(midi: Int, overlap: Double)] = []

        for note in notes {
            let overlap = min(note.end, end) - max(note.start, start)
            guard overlap > 1e-9 else { continue }
            var weight = overlap
            if note.start >= start {
                let beatPosition = (note.start - start) / beatLength
                if abs(beatPosition - beatPosition.rounded()) < 1e-6 { weight *= onBeatWeight }
            }
            chroma[note.pitchClass.value] += weight
            sounding.append((note.midi, overlap))
        }
        guard !sounding.isEmpty else { return (chroma, nil) }

        // Bass = lowest note that rings for at least a quarter of the window.
        let length = end - start
        let sustained = sounding.filter { $0.overlap >= 0.25 * length }.map { $0.midi }
        let lowest = sustained.min() ?? sounding.map { $0.midi }.min()!
        return (chroma, PitchClass(lowest))
    }
}
