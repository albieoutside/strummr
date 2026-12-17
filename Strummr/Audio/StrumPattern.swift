//
//  StrumPattern.swift
//  Strummr
//
//  Strumming patterns: 4 to 8 counts long (1 & 2 & 3 & 4 & … up to 8 &), split into
//  8th notes or 16th notes (1 e & a 2 e & a …). Each step is a down-strum, an
//  up-strum, a muted "chuck", a rest — or, for fingerpicking, one string picked on
//  its own (the bass, the other bass string, string 3, 2 or 1, or a pinch of bass
//  and string 1 together). Built-in presets plus your own patterns.
//

import Foundation

nonisolated enum StrumDirection: String, Codable, CaseIterable, Sendable {
    case down, up
    /// A light "ghost" down-strum: just brushing the top strings, much quieter.
    case ghost
    /// A muted, percussive "chuck": strum while resting the hand on the strings.
    case mute

    // Fingerpicking: one string at a time. Strings are counted from the chord's shape,
    // so "bass" is always the chord's lowest note (the 5th string on C, the 4th on D).
    /// Thumb on the chord's bass note.
    case bass
    /// Thumb on the next string up (the alternating bass in Travis picking).
    case altBass
    /// The A string (5th).
    case string5
    /// The D string (4th), often the thumb's other string.
    case string4
    /// The G string (3rd), usually the index finger.
    case string3
    /// The B string (2nd), usually the middle finger.
    case string2
    /// The high e string (1st), usually the ring finger.
    case string1
    /// Bass and high e together.
    case pinch

    /// Picks one string (or a pinch) rather than strumming.
    var isPick: Bool {
        switch self {
        case .down, .up, .ghost, .mute: false
        case .bass, .altBass, .string5, .string4, .string3, .string2, .string1, .pinch: true
        }
    }

    static let strums: [StrumDirection] = [.down, .up, .ghost, .mute]
    /// The picks the editor cycles through (string 5 only comes in from chord sheets).
    static let picks: [StrumDirection] = [.bass, .altBass, .string4, .string3, .string2, .string1, .pinch]

    var symbolName: String {
        switch self {
        case .down: "arrow.down"
        case .up: "arrow.up"
        case .ghost: "chevron.down"
        case .mute: "xmark"
        case .bass: "b.circle.fill"
        case .altBass: "b.circle"
        case .string5: "5.circle"
        case .string4: "4.circle"
        case .string3: "3.circle"
        case .string2: "2.circle"
        case .string1: "1.circle"
        case .pinch: "p.circle.fill"
        }
    }

    var label: String {
        switch self {
        case .down: "Down"
        case .up: "Up"
        case .ghost: "Ghost"
        case .mute: "Mute"
        case .bass: "Bass"
        case .altBass: "Other bass"
        case .string5: "String 5"
        case .string4: "String 4"
        case .string3: "String 3"
        case .string2: "String 2"
        case .string1: "String 1"
        case .pinch: "Pinch"
        }
    }

    /// Which of the chord's notes this step plays, as positions in its notes from low
    /// to high (`count` notes in all).
    func noteIndices(count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let top = count - 1
        switch self {
        case .down, .mute: return Array(0..<count)
        case .up: return Array(max(0, count - 4)..<count)
        case .ghost: return Array(max(0, count - 3)..<count)
        case .bass: return [0]
        case .altBass: return [min(1, top)]
        // Open shapes always ring down to the top string, so counting from the top
        // finds the right string even when the low strings are muted.
        case .string5: return [max(0, count - 5)]
        case .string4: return [max(0, count - 4)]
        case .string3: return [max(0, count - 3)]
        case .string2: return [max(0, count - 2)]
        case .string1: return [top]
        case .pinch: return top > 0 ? [0, top] : [0]
        }
    }
}

/// How loud the guitar plays from a chord on (set per chord in the song builder).
nonisolated enum Dynamics: String, Codable, CaseIterable, Sendable {
    case verySoft, soft, medium, loud, veryLoud
    /// A crescendo: grows from the current level to loud over the chord.
    case build

    var title: String {
        switch self {
        case .verySoft: "Very soft"
        case .soft: "Soft"
        case .medium: "Medium"
        case .loud: "Loud"
        case .veryLoud: "Very loud"
        case .build: "Build up"
        }
    }

    var symbolName: String {
        switch self {
        case .verySoft: "speaker"
        case .soft: "speaker.wave.1"
        case .medium: "speaker.wave.2"
        case .loud: "speaker.wave.3"
        case .veryLoud: "speaker.wave.3.fill"
        case .build: "chart.line.uptrend.xyaxis"
        }
    }

    /// Music marking: pp, p, mf, f, ff, cresc.
    var marking: String {
        switch self {
        case .verySoft: "pp"
        case .soft: "p"
        case .medium: "mf"
        case .loud: "f"
        case .veryLoud: "ff"
        case .build: "cresc."
        }
    }

    /// Volume relative to an unmarked song (medium = how Strummr always sounded).
    var level: Float {
        switch self {
        case .verySoft: 0.25
        case .soft: 0.45
        case .medium: 1.0
        case .loud, .build: 1.35
        case .veryLoud: 1.65
        }
    }

    /// One step quieter (a build counts as medium).
    var softer: Dynamics {
        switch self {
        case .verySoft, .soft: .verySoft
        case .medium, .build: .soft
        case .loud: .medium
        case .veryLoud: .loud
        }
    }
}

nonisolated struct StrumPattern: Identifiable, Hashable, Codable, Sendable {
    var id: UUID
    var name: String
    /// One bar of steps. nil = don't strum, let the chord ring.
    var steps: [StrumDirection?]
    /// 2 = 8th notes, 4 = 16th notes.
    var stepsPerQuarter: Int
    var isBuiltIn: Bool

    init(id: UUID = UUID(),
         name: String,
         steps: [StrumDirection?],
         stepsPerQuarter: Int = 2,
         isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.steps = steps
        self.stepsPerQuarter = stepsPerQuarter
        self.isBuiltIn = isBuiltIn
    }

    /// Length of one step in quarter notes.
    var stepLength: Double { 1.0 / Double(max(1, stepsPerQuarter)) }

    /// How many counts (beats) the pattern lasts before it repeats.
    var beats: Int { max(1, steps.count / max(1, stepsPerQuarter)) }

    /// Patterns can be 4 to 8 counts long.
    static let beatRange = 4...8

    /// The same pattern made longer (new counts are rests) or shorter (cut off at the end).
    func withBeats(_ count: Int) -> StrumPattern {
        let target = min(max(count, Self.beatRange.lowerBound), Self.beatRange.upperBound) * max(1, stepsPerQuarter)
        var copy = self
        if copy.steps.count > target {
            copy.steps = Array(copy.steps.prefix(target))
        } else {
            copy.steps += Array(repeating: nil, count: target - copy.steps.count)
        }
        return copy
    }

    /// Has picked strings in it (so a chord change is played with a bass note, not a strum).
    var isFingerpicking: Bool { steps.contains { $0?.isPick == true } }

    func step(at slot: Int) -> StrumDirection? {
        guard !steps.isEmpty else { return .down }
        return steps[slot % steps.count]
    }

    /// Text form like "D - D U - U D U" (X = mute).
    var shorthand: String {
        steps.map { step in
            switch step {
            case .down: "D"
            case .up: "U"
            case .ghost: "g"
            case .mute: "X"
            case .bass: "B"
            case .altBass: "b"
            case .string5: "5"
            case .string4: "4"
            case .string3: "3"
            case .string2: "2"
            case .string1: "1"
            case .pinch: "P"
            case nil: "-"
            }
        }
        .joined(separator: " ")
    }

    /// Counting syllables for each step: "1 & 2 &" or "1 e & a 2 e & a".
    var counts: [String] {
        let syllables = stepsPerQuarter == 4 ? ["", "e", "&", "a"] : ["", "&"]
        return steps.indices.map { i in
            let beat = i / stepsPerQuarter + 1
            let sub = i % stepsPerQuarter
            if sub == 0 { return "\(beat)" }
            return sub < syllables.count ? syllables[sub] : "·"
        }
    }

    /// The same pattern in 8ths (2) or 16ths (4). Going to 16ths keeps every strum
    /// on its 8th-note position; going to 8ths keeps the strums on 8th positions.
    func resampled(toStepsPerQuarter newValue: Int) -> StrumPattern {
        guard newValue != stepsPerQuarter, newValue > 0 else { return self }
        var copy = self
        copy.steps = (0..<(beats * newValue)).map { i in
            let time = Double(i) / Double(newValue)                  // in quarter notes
            let oldIndex = time * Double(stepsPerQuarter)
            guard oldIndex == oldIndex.rounded() else { return nil }  // falls between old steps
            let index = Int(oldIndex)
            return steps.indices.contains(index) ? steps[index] : nil
        }
        copy.stepsPerQuarter = newValue
        return copy
    }

    // MARK: - Presets

    private static func builtIn(_ uuid: String, _ name: String, _ steps: [StrumDirection?],
                                perQuarter: Int = 2) -> StrumPattern {
        StrumPattern(id: UUID(uuidString: uuid) ?? UUID(), name: name, steps: steps,
                     stepsPerQuarter: perQuarter, isBuiltIn: true)
    }

    static let wholeNotes = builtIn("8A1F2C3E-0000-4000-8000-000000000001", "One strum per bar",
                                    [.down, nil, nil, nil, nil, nil, nil, nil])
    static let downBeats = builtIn("8A1F2C3E-0000-4000-8000-000000000002", "Down on the beat",
                                   [.down, nil, .down, nil, .down, nil, .down, nil])
    static let ballad = builtIn("8A1F2C3E-0000-4000-8000-000000000003", "Ballad",
                                [.down, nil, nil, nil, .down, nil, .down, .up])
    static let oldFaithful = builtIn("8A1F2C3E-0000-4000-8000-000000000004", "Old Faithful",
                                     [.down, nil, .down, .up, nil, .up, .down, .up])
    static let eighths = builtIn("8A1F2C3E-0000-4000-8000-000000000005", "Eighth notes",
                                 [.down, .up, .down, .up, .down, .up, .down, .up])
    static let reggae = builtIn("8A1F2C3E-0000-4000-8000-000000000006", "Chuck on 2 & 4",
                                [.down, nil, .mute, nil, .down, .up, .mute, .up])
    static let funk16 = builtIn("8A1F2C3E-0000-4000-8000-000000000007", "Sixteenth funk",
                                [.down, nil, .mute, .up, nil, .up, .down, .up,
                                 .down, nil, .mute, .up, nil, .up, .mute, .up],
                                perQuarter: 4)

    static let halfTime = builtIn("8A1F2C3E-0000-4000-8000-000000000008", "Half-time",
                                  [.down, nil, nil, nil, .ghost, nil, nil, nil])
    static let eighthDowns = builtIn("8A1F2C3E-0000-4000-8000-000000000009", "Driving downs",
                                     [.down, .down, .down, .down, .down, .down, .down, .down])

    // Fingerpicking
    static let simplePicking = builtIn("8A1F2C3E-0000-4000-8000-000000000010", "Simple picking",
                                       [.bass, nil, .string3, nil, .string2, nil, .string1, nil])
    static let arpeggio = builtIn("8A1F2C3E-0000-4000-8000-000000000011", "Arpeggio",
                                  [.bass, .string3, .string2, .string1, .string2, .string3, .string2, .string3])
    static let travisPicking = builtIn("8A1F2C3E-0000-4000-8000-000000000012", "Travis picking",
                                       [.pinch, .string2, .altBass, .string3, .bass, .string2, .altBass, .string3])

    static let presets: [StrumPattern] = [.wholeNotes, .downBeats, .halfTime, .ballad, .oldFaithful, .eighths,
                                          .eighthDowns, .reggae, .funk16,
                                          .simplePicking, .arpeggio, .travisPicking]
}

// MARK: - Pattern changes within a song

/// Which strumming pattern to use where: a starting pattern, plus changes that
/// take effect from a point in the song (in quarter notes from the start).
nonisolated struct StrumPlan: Hashable, Sendable {
    nonisolated struct Change: Hashable, Sendable {
        /// Where the new pattern starts, in quarter notes from the start of the song.
        var start: Double
        var pattern: StrumPattern
    }

    /// A change in how loud the guitar plays, from `start` on (quarter notes).
    nonisolated struct VolumeChange: Hashable, Sendable {
        var start: Double
        var dynamics: Dynamics
        /// For a build: where it reaches full volume.
        var end: Double
    }

    /// A stretch that slows down (ritardando), in quarter notes. The tempo eases down to
    /// `TempoRamp.endFactor` of where it started; right after a ramp it's back to the
    /// song's tempo, unless another ramp follows straight on (then it keeps slowing).
    nonisolated struct TempoRamp: Hashable, Sendable {
        var start: Double
        var end: Double

        /// How much slower the tempo is at the end of a ramp.
        static let endFactor = 0.8
    }

    var base: StrumPattern
    /// Sorted by `start`.
    private(set) var changes: [Change]
    /// Sorted by `start`. None = medium all the way through.
    private(set) var volumes: [VolumeChange]
    /// Sorted by `start`. None = steady tempo.
    private(set) var ramps: [TempoRamp]
    /// The tempo (× the song's) where each ramp starts.
    private var rampStartFactors: [Double]

    init(_ base: StrumPattern, changes: [Change] = [], volumes: [VolumeChange] = [], ramps: [TempoRamp] = []) {
        self.base = base
        self.changes = changes.sorted { $0.start < $1.start }
        self.volumes = volumes.sorted { $0.start < $1.start }
        let sortedRamps = ramps.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        self.ramps = sortedRamps
        var factors: [Double] = []
        for (i, ramp) in sortedRamps.enumerated() {
            if i > 0, abs(sortedRamps[i - 1].end - ramp.start) < 1e-6 {
                factors.append(factors[i - 1] * TempoRamp.endFactor)
            } else {
                factors.append(1)
            }
        }
        rampStartFactors = factors
    }

    /// The tempo at a point, as a multiple of the song's tempo (1 = steady).
    func tempoFactor(at quarter: Double) -> Double {
        for (i, ramp) in ramps.enumerated() where quarter >= ramp.start && quarter < ramp.end {
            let progress = (quarter - ramp.start) / (ramp.end - ramp.start)
            return rampStartFactors[i] * (1 - (1 - TempoRamp.endFactor) * progress)
        }
        return 1
    }

    /// Seconds between two points in the song, taking slow-downs into account.
    func seconds(from start: Double, to end: Double, secondsPerQuarter: Double) -> Double {
        secondsPerQuarter * (steadyQuarters(upTo: end) - steadyQuarters(upTo: start))
    }

    /// How many quarter notes at the song's tempo it takes to reach `quarter`.
    private func steadyQuarters(upTo quarter: Double) -> Double {
        var total = quarter
        for (i, ramp) in ramps.enumerated() where quarter > ramp.start {
            // Inside the ramp the tempo is f(q) = a·(1 − k·(q − start)), a straight line,
            // so the time taken is the integral of 1/f: a logarithm.
            let a = rampStartFactors[i]
            let k = (1 - TempoRamp.endFactor) / (ramp.end - ramp.start)
            let upTo = min(quarter, ramp.end) - ramp.start
            let slowed = -log(1 - k * upTo) / (a * k)
            total += slowed - upTo
        }
        return total
    }

    /// How loud the guitar plays at a point in the song (1 = medium).
    func volume(at quarter: Double) -> Float {
        guard let index = volumes.lastIndex(where: { $0.start <= quarter + 1e-6 }) else { return Dynamics.medium.level }
        let change = volumes[index]
        guard change.dynamics == .build else { return change.dynamics.level }
        // A build grows from wherever it was before to loud.
        let from = volume(at: change.start - 1e-3)
        let length = max(change.end - change.start, 1e-6)
        let progress = Float(min(max((quarter - change.start) / length, 0), 1))
        return from + (Dynamics.build.level - from) * progress
    }

    /// The pattern in effect at a point in the song.
    func pattern(at quarter: Double) -> StrumPattern {
        changes.last { $0.start <= quarter + 1e-6 }?.pattern ?? base
    }

    /// Where the pattern in effect at `quarter` started (0 for the main pattern).
    func patternStart(at quarter: Double) -> Double {
        changes.last { $0.start <= quarter + 1e-6 }?.start ?? 0
    }

    var hasChanges: Bool { !changes.isEmpty }
}

// MARK: - How a recording is played

/// Whether a recording sounds strummed, fingerpicked, or like one strum per chord left
/// to ring (see `AudioChordAnalyzer.playingStyle`).
nonisolated enum PlayingStyle: String, Codable, CaseIterable, Sendable {
    case strummed
    case fingerpicked
    /// One strum when the chord changes, then let it ring.
    case singleStrums

    var title: String {
        switch self {
        case .strummed: "Strummed"
        case .fingerpicked: "Fingerpicked"
        case .singleStrums: "One strum per chord"
        }
    }

    /// A pattern to start from. Slow fingerpicking gets a rolling arpeggio, faster gets
    /// Travis picking (8th notes at a fast tempo are too quick to roll through).
    func suggestedPattern(bpm: Double) -> StrumPattern {
        switch self {
        case .strummed: bpm >= 150 ? .downBeats : .oldFaithful
        case .fingerpicked: bpm >= 130 ? .simplePicking : (bpm >= 100 ? .travisPicking : .arpeggio)
        case .singleStrums: .wholeNotes
        }
    }
}
