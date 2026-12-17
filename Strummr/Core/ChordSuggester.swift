//
//  ChordSuggester.swift
//  Strummr
//
//  Ideas for the next chord, based on the song's key and the feel you pick
//  (happy, sad, dreamy, epic). Suggestions use well-worn moves that songwriters
//  lean on (vi → IV, IV → iv, ♭VI → ♭VII → I…) plus line clichés: the chord
//  holds while one note slides a half step at a time (Am → Am(maj7) → Am7 → Am6).
//
//  Everything is worked out in scale degrees, so it fits any key. A minor key is
//  treated as its relative major (A minor's home chord is the vi of C major).
//

import Foundation

nonisolated enum SongMood: String, Codable, CaseIterable, Identifiable, Sendable {
    case happy, sad, dreamy, epic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .happy: "Happy"
        case .sad: "Sad"
        case .dreamy: "Dreamy"
        case .epic: "Epic"
        }
    }

    var symbolName: String {
        switch self {
        case .happy: "sun.max.fill"
        case .sad: "cloud.rain.fill"
        case .dreamy: "moon.stars.fill"
        case .epic: "flame.fill"
        }
    }
}

nonisolated struct ChordSuggestion: Identifiable, Hashable, Sendable {
    /// One chord, or a short run of chords (a line cliché, a turnaround…).
    var chords: [Chord]
    /// Why it works, in a few words.
    var reason: String
    /// Key spelling (flats or sharps).
    var preferFlats: Bool

    var symbols: [String] { chords.map { $0.symbol(preferFlats: preferFlats) } }
    var id: String { symbols.joined(separator: "→") }
    var label: String { symbols.joined(separator: " → ") }
}

nonisolated enum ChordSuggester {
    /// A chord as a scale degree: semitones above the major tonic, and its quality.
    nonisolated struct Degree: Hashable, Sendable {
        var offset: Int
        var quality: ChordQuality

        func chord(tonic: PitchClass) -> Chord {
            Chord(root: tonic.transposed(by: offset), quality: quality)
        }
    }

    /// Roman numerals relative to the major key (lowercase = minor).
    static let degrees: [String: Degree] = [
        "I": Degree(offset: 0, quality: .major), "ii": Degree(offset: 2, quality: .minor),
        "iii": Degree(offset: 4, quality: .minor), "IV": Degree(offset: 5, quality: .major),
        "V": Degree(offset: 7, quality: .major), "vi": Degree(offset: 9, quality: .minor),
        "vii°": Degree(offset: 11, quality: .diminished),
        // Borrowed and secondary chords
        "II": Degree(offset: 2, quality: .major), "III": Degree(offset: 4, quality: .major),
        "iv": Degree(offset: 5, quality: .minor), "v": Degree(offset: 7, quality: .minor),
        "bIII": Degree(offset: 3, quality: .major), "bVI": Degree(offset: 8, quality: .major),
        "bVII": Degree(offset: 10, quality: .major),
        // Colors
        "Imaj7": Degree(offset: 0, quality: .major7), "IVmaj7": Degree(offset: 5, quality: .major7),
        "ii7": Degree(offset: 2, quality: .minor7), "iii7": Degree(offset: 4, quality: .minor7),
        "vi7": Degree(offset: 9, quality: .minor7), "V7": Degree(offset: 7, quality: .dominant7),
        "V7sus4": Degree(offset: 7, quality: .sevenSus4), "Iadd9": Degree(offset: 0, quality: .add9),
        "iv6": Degree(offset: 5, quality: .minor6),
    ]

    private typealias Move = (path: [String], reason: String)

    /// For each mood: from this numeral → ideas.
    private static let moves: [SongMood: [String: [Move]]] = [
        .happy: [
            "I": [(["IV"], "The happy lift"), (["V"], "Bright and driving"),
                  (["vi", "IV", "V"], "The feel-good loop")],
            "ii": [(["V"], "Sets up home"), (["V", "I"], "ii–V–I, the surest way home")],
            "iii": [(["IV"], "Steps up into the light"), (["vi"], "A gentle turn")],
            "IV": [(["V"], "Builds up"), (["I"], "Lands home"), (["ii", "V"], "A longer build")],
            "V": [(["I"], "Home sweet home"), (["IV"], "Keeps it rolling"), (["vi"], "A little surprise")],
            "vi": [(["IV"], "Brightens back up"), (["ii", "V"], "Walks back home"), (["V"], "Climbs out")],
            "bVII": [(["IV"], "A sunny rock move"), (["I"], "Back home")],
        ],
        .sad: [
            "I": [(["vi"], "From bright to wistful"), (["iii"], "A quiet, sinking turn"),
                  (["IV", "iv"], "The minor-four sigh")],
            "ii": [(["vi"], "Sinks back to the sad home chord"), (["bVI"], "A heavy, dark step")],
            "iii": [(["vi"], "Falls into sadness"), (["IV"], "A tender lift")],
            "IV": [(["iv"], "Major four to minor four: an instant ache"), (["vi"], "Back to the sad home chord"),
                   (["I"], "Softly home")],
            "iv": [(["I"], "The sigh back home"), (["vi"], "Stays in the dark")],
            "V": [(["vi"], "The floor drops out: you expect home, it falls to minor"),
                  (["IV"], "Pulls back, unresolved")],
            "vi": [(["IV"], "The heartbreak move"), (["iii"], "Stays in the shadows"),
                   (["III"], "A dramatic pull back into the minor"), (["ii"], "Down a step in sadness")],
            "III": [(["vi"], "Resolves into the sad minor")],
            "bVI": [(["bVII", "vi"], "Rises, then falls back")],
            "bVII": [(["vi"], "Slips back into the minor")],
        ],
        .dreamy: [
            "I": [(["IVmaj7"], "Soft and floating"), (["iii7"], "A hazy drift"), (["vi7"], "Mellow and warm")],
            "Imaj7": [(["IVmaj7"], "Soft and floating"), (["iii7"], "A hazy drift"), (["ii7"], "Smooth and easy")],
            "ii": [(["V7sus4"], "Floats without landing"), (["Imaj7"], "Settles softly")],
            "iii": [(["vi7"], "Keeps drifting"), (["IVmaj7"], "Opens up")],
            "IV": [(["Imaj7"], "Gently home"), (["iii7"], "Drifts down"), (["iv6"], "A bittersweet glow")],
            "V": [(["vi7"], "A soft landing"), (["IVmaj7"], "Floats back")],
            "vi": [(["IVmaj7"], "Opens up"), (["ii7"], "Smooth and easy"), (["iii7"], "Hazy")],
        ],
        .epic: [
            "I": [(["bVII"], "Big and anthemic"), (["bVI", "bVII"], "The cinematic climb"), (["V"], "Stadium-sized")],
            "ii": [(["IV"], "Builds tension"), (["V"], "Pushes forward")],
            "iii": [(["IV"], "Starts the climb")],
            "IV": [(["I"], "Lands big"), (["V"], "Keeps climbing")],
            "V": [(["vi"], "A dramatic turn"), (["IV"], "Rides the wave")],
            "vi": [(["IV", "I", "V"], "The anthem loop"), (["IV"], "Opens wide"), (["bVI"], "Goes dark and huge")],
            "bVI": [(["bVII"], "Rising to the peak"), (["bVII", "I"], "The movie-trailer finish")],
            "bVII": [(["I"], "Lands big"), (["IV"], "Keeps it massive")],
        ],
    ]

    /// Starting progressions for an empty song (numerals and a key that sits well on guitar).
    private static let openers: [SongMood: [(path: [String], key: MusicalKey, reason: String)]] = [
        .happy: [(["I", "V", "vi", "IV"], MusicalKey(tonic: PitchClass(7), isMinor: false), "The four-chord pop song"),
                 (["I", "IV", "V", "IV"], MusicalKey(tonic: PitchClass(2), isMinor: false), "Sunny and simple")],
        .sad: [(["vi", "IV", "I", "V"], MusicalKey(tonic: PitchClass(9), isMinor: true), "The heartbreak loop"),
               (["vi", "III", "vi", "iv"], MusicalKey(tonic: PitchClass(4), isMinor: true), "Dark and dramatic")],
        .dreamy: [(["Imaj7", "IVmaj7"], MusicalKey(tonic: PitchClass(0), isMinor: false), "Floating back and forth"),
                  (["vi7", "IVmaj7", "Imaj7", "V7sus4"], MusicalKey(tonic: PitchClass(7), isMinor: false), "Soft and hazy")],
        .epic: [(["vi", "IV", "I", "V"], MusicalKey(tonic: PitchClass(4), isMinor: true), "The anthem loop"),
                (["I", "bVI", "bVII", "I"], MusicalKey(tonic: PitchClass(2), isMinor: false), "The cinematic climb")],
    ]

    // MARK: - Public

    /// Ideas for what could come after `chord`.
    static func suggestions(after chord: Chord, in key: MusicalKey, mood: SongMood) -> [ChordSuggestion] {
        // Work out where the chord sits in the key; if it doesn't fit, treat it as its own home chord.
        var key = key
        var numeral = self.numeral(for: chord, in: key)
        if numeral == nil {
            key = MusicalKey(tonic: chord.root, isMinor: isMinorish(chord))
            numeral = self.numeral(for: chord, in: key)
        }
        guard let numeral else { return [] }
        let tonic = majorTonic(of: key)

        var result: [ChordSuggestion] = []
        // Line clichés first: they grow out of the chord itself.
        if let cliche = lineCliche(from: chord, mood: mood) {
            result.append(ChordSuggestion(chords: cliche.chords, reason: cliche.reason, preferFlats: key.prefersFlats))
        }
        let table = moves[mood] ?? [:]
        let ideas = table[numeral] ?? table[isMinorish(chord) ? "vi" : "I"] ?? []
        for idea in ideas {
            let chords = idea.path.compactMap { degrees[$0]?.chord(tonic: tonic) }
            guard chords.count == idea.path.count, chords.first != chord else { continue }
            result.append(ChordSuggestion(chords: chords, reason: idea.reason, preferFlats: key.prefersFlats))
        }
        var seen = Set<String>()
        return Array(result.filter { seen.insert($0.id).inserted }.prefix(4))
    }

    /// Opening progressions for a song with no chords yet.
    static func openingIdeas(for mood: SongMood) -> [ChordSuggestion] {
        (openers[mood] ?? []).map { opener in
            let tonic = majorTonic(of: opener.key)
            let chords = opener.path.compactMap { degrees[$0]?.chord(tonic: tonic) }
            return ChordSuggestion(chords: chords, reason: opener.reason, preferFlats: opener.key.prefersFlats)
        }
    }

    /// The key a list of chords is most likely in. Chord tones are weighted by how long
    /// each chord lasts, and the first chord gets a nudge (songs usually start at home).
    static func key(for chords: [(chord: Chord, beats: Int)]) -> MusicalKey {
        guard let first = chords.first?.chord else { return MusicalKey(tonic: PitchClass(7), isMinor: false) }
        if Set(chords.map { $0.chord }).count == 1 {
            return MusicalKey(tonic: first.root, isMinor: isMinorish(first))
        }
        var weights = [Double](repeating: 0, count: 12)
        for (chord, beats) in chords {
            for pitch in chord.pitchClasses { weights[pitch.value] += Double(max(1, beats)) }
            weights[chord.root.value] += 0.5 * Double(max(1, beats))
        }
        var best = MusicalKey(tonic: first.root, isMinor: isMinorish(first))
        var bestScore = -Double.infinity
        for tonic in 0..<12 {
            for isMinor in [false, true] {
                let candidate = MusicalKey(tonic: PitchClass(tonic), isMinor: isMinor)
                var score = KeyDetector.correlation(weights, KeyDetector.profile(for: candidate))
                if candidate.tonic == first.root, candidate.isMinor == isMinorish(first) { score += 0.15 }
                if score > bestScore {
                    bestScore = score
                    best = candidate
                }
            }
        }
        return best
    }

    // MARK: - Helpers

    static func isMinorish(_ chord: Chord) -> Bool {
        let intervals = Set(chord.quality.intervals.map { $0 % 12 })
        return intervals.contains(3) && !intervals.contains(4)
    }

    private static func isDiminished(_ chord: Chord) -> Bool {
        let intervals = Set(chord.quality.intervals.map { $0 % 12 })
        return intervals.contains(3) && intervals.contains(6) && !intervals.contains(7)
    }

    /// The major key whose scale the numerals are counted in.
    static func majorTonic(of key: MusicalKey) -> PitchClass {
        key.isMinor ? key.tonic.transposed(by: 3) : key.tonic
    }

    /// The chord's roman numeral in the key, or nil if it doesn't belong.
    static func numeral(for chord: Chord, in key: MusicalKey) -> String? {
        let offset = ((chord.root.value - majorTonic(of: key).value) % 12 + 12) % 12
        if isDiminished(chord) { return offset == 11 ? "vii°" : nil }
        let minor = isMinorish(chord)
        if chord.quality == .major7, offset == 0 { return "Imaj7" }
        switch (offset, minor) {
        case (0, false): return "I"
        case (2, true): return "ii"
        case (2, false): return "II"
        case (4, true): return "iii"
        case (4, false): return "III"
        case (5, false): return "IV"
        case (5, true): return "iv"
        case (7, false): return "V"
        case (7, true): return "v"
        case (9, true): return "vi"
        case (3, false): return "bIII"
        case (8, false): return "bVI"
        case (10, false): return "bVII"
        default: return nil
        }
    }

    /// The chord holds while one note slides by half steps.
    /// Minor (sad): root slides down — Am → Am(maj7) → Am7 → Am6.
    /// Major (dreamy): fifth slides up — C → Caug → C6 → C7.
    private static func lineCliche(from chord: Chord, mood: SongMood) -> (chords: [Chord], reason: String)? {
        switch (mood, chord.quality) {
        case (.sad, .minor):
            return ([.minorMajor7, .minor7, .minor6].map { Chord(root: chord.root, quality: $0) },
                    "Line cliché: the chord holds while one note slides down")
        case (.dreamy, .major):
            return ([.augmented, .major6, .dominant7].map { Chord(root: chord.root, quality: $0) },
                    "Rising line cliché: one note climbs while the chord holds")
        default:
            return nil
        }
    }
}
