//
//  UserSong.swift
//  Strummr
//
//  A song you write yourself: lines of lyrics with chords dropped onto words
//  or into the gaps between them. Each chord lasts a number of beats (a full bar
//  of 4 by default), and the song turns into a ChordChart so it plays with the
//  same strumming engine.
//

import Foundation

nonisolated struct PlacedChord: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    /// Chord symbol, e.g. "Am7".
    var symbol: String
    /// The word the chord sits above. Equal to the word count = end of the line.
    var wordIndex: Int
    /// How long the chord lasts when played back.
    var beats: Int = 4
    /// Switch to this strumming pattern from this chord on (nil = keep the current one).
    var patternName: String? = nil
    /// True = the chord sits in the gap just before word `wordIndex`, between two words.
    var betweenWords: Bool = false
    /// When the chord actually comes in, in 16th notes (quarter beats): −2 = half a beat
    /// early (a "push": it lands on the "&" before the beat), −4 = a beat early,
    /// 0 = on the beat, +2 = half a beat late.
    var offsetSixteenths: Int = 0
    /// How loud the guitar plays from this chord on (nil = keep the current volume).
    var dynamics: Dynamics? = nil

    var chord: Chord? { Chord(symbol: symbol) }

    /// "N.C." (no chord): a stop. The guitar is silenced for this long.
    static let restSymbol = "N.C."

    static func isRestSymbol(_ text: String) -> Bool {
        let letters = text.uppercased().filter { $0.isLetter }
        return letters == "NC" || letters == "REST"
    }

    var isRest: Bool { Self.isRestSymbol(symbol) }

    init(id: UUID = UUID(), symbol: String, wordIndex: Int, beats: Int = 4,
         patternName: String? = nil, betweenWords: Bool = false, offsetSixteenths: Int = 0,
         dynamics: Dynamics? = nil) {
        self.id = id
        self.symbol = symbol
        self.wordIndex = wordIndex
        self.beats = beats
        self.patternName = patternName
        self.betweenWords = betweenWords
        self.offsetSixteenths = offsetSixteenths
        self.dynamics = dynamics
    }

    private enum CodingKeys: String, CodingKey {
        case id, symbol, wordIndex, beats, patternName, betweenWords, offsetSixteenths, dynamics
        /// Version 19 saved the timing in eighth notes.
        case offsetEighths
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(symbol, forKey: .symbol)
        try container.encode(wordIndex, forKey: .wordIndex)
        try container.encode(beats, forKey: .beats)
        try container.encodeIfPresent(patternName, forKey: .patternName)
        try container.encode(betweenWords, forKey: .betweenWords)
        try container.encode(offsetSixteenths, forKey: .offsetSixteenths)
        try container.encodeIfPresent(dynamics, forKey: .dynamics)
    }

    /// Songs saved by older versions don't have the newer fields.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        symbol = try container.decode(String.self, forKey: .symbol)
        wordIndex = try container.decode(Int.self, forKey: .wordIndex)
        beats = try container.decodeIfPresent(Int.self, forKey: .beats) ?? 4
        patternName = try container.decodeIfPresent(String.self, forKey: .patternName)
        betweenWords = try container.decodeIfPresent(Bool.self, forKey: .betweenWords) ?? false
        if let sixteenths = try container.decodeIfPresent(Int.self, forKey: .offsetSixteenths) {
            offsetSixteenths = sixteenths
        } else {
            offsetSixteenths = 2 * (try container.decodeIfPresent(Int.self, forKey: .offsetEighths) ?? 0)
        }
        dynamics = try container.decodeIfPresent(Dynamics.self, forKey: .dynamics)
    }
}

nonisolated struct LyricLine: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var text: String = ""
    var chords: [PlacedChord] = []
    /// Slow down across this line (ritardando). Optional so older saves still load.
    var ritardando: Bool? = nil

    var words: [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Where a chord shows up, clamped in case words were deleted after it was placed.
    func slot(for chord: PlacedChord) -> Int {
        min(max(chord.wordIndex, 0), words.count)
    }

    /// Position along the line: word i is i, the gap before word i is i − 0.5.
    func position(for chord: PlacedChord) -> Double {
        Double(slot(for: chord)) - (chord.betweenWords ? 0.5 : 0)
    }

    /// Chords in playing order: along the line, then in the order they were added.
    var orderedChords: [PlacedChord] {
        chords.enumerated()
            .sorted { (position(for: $0.element), $0.offset) < (position(for: $1.element), $1.offset) }
            .map { $0.element }
    }

    /// Chords sitting on word `index` (or in the gap before it).
    func chords(at index: Int, betweenWords: Bool) -> [PlacedChord] {
        orderedChords.filter { slot(for: $0) == index && $0.betweenWords == betweenWords }
    }
}

nonisolated struct UserSong: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title = "Untitled Song"
    var tempo: Double = 90
    var patternName = StrumPattern.oldFaithful.name
    var lines: [LyricLine] = [LyricLine()]
    var updatedAt = Date()
    /// The feel you're going for; suggestions follow it. nil = no suggestions.
    var mood: SongMood? = nil
    /// Saved capo fret (nil = no capo). Use `capo`; this is optional so older songs load.
    var capoFret: Int? = nil

    /// The fret the capo is on (0 = none). Chords are written as the shapes you play;
    /// with a capo they sound higher.
    var capo: Int {
        get { capoFret ?? 0 }
        set { capoFret = newValue > 0 ? min(newValue, 11) : nil }
    }

    /// The song's pattern among the built-in presets (Old Faithful if it's a custom one).
    var pattern: StrumPattern { resolvedPattern(in: StrumPattern.presets) }

    /// The song's pattern among `patterns` (presets + your own), Old Faithful if it was deleted.
    func resolvedPattern(in patterns: [StrumPattern]) -> StrumPattern {
        patterns.first { $0.name == patternName } ?? .oldFaithful
    }

    /// Every placed chord that can be played, in song order.
    /// Chords (and stops) in the order they play.
    var playbackOrder: [PlacedChord] {
        lines.flatMap { $0.orderedChords }.filter { $0.chord != nil || $0.isRest }
    }

    /// Distinct chords used, in order of first appearance.
    var usedSymbols: [String] {
        var seen = Set<String>()
        return playbackOrder.map(\.symbol).filter { seen.insert($0).inserted }
    }

    var totalBeats: Int {
        playbackOrder.reduce(0) { $0 + max(1, $1.beats) }
    }

    // MARK: - Editing

    @discardableResult
    mutating func place(_ symbol: String, inLine lineID: UUID, atWord wordIndex: Int,
                        betweenWords: Bool = false, beats: Int = 4) -> UUID? {
        guard let index = lines.firstIndex(where: { $0.id == lineID }) else { return nil }
        let placed = PlacedChord(symbol: symbol, wordIndex: wordIndex, beats: beats, betweenWords: betweenWords)
        lines[index].chords.append(placed)
        return placed.id
    }

    mutating func move(_ chordID: UUID, toLine lineID: UUID, atWord wordIndex: Int, betweenWords: Bool = false) {
        guard let location = locate(chordID),
              let target = lines.firstIndex(where: { $0.id == lineID }) else { return }
        var placed = lines[location.line].chords.remove(at: location.chord)
        placed.wordIndex = wordIndex
        placed.betweenWords = betweenWords
        lines[target].chords.append(placed)
    }

    /// Puts new chords right after an existing one (same spot, played next), each as long
    /// as that chord. Returns the IDs of the new chords.
    @discardableResult
    mutating func insert(_ symbols: [String], after chordID: UUID) -> [UUID] {
        guard let location = locate(chordID) else { return [] }
        let anchor = lines[location.line].chords[location.chord]
        let new = symbols.map {
            PlacedChord(symbol: $0, wordIndex: anchor.wordIndex, beats: anchor.beats, betweenWords: anchor.betweenWords)
        }
        lines[location.line].chords.insert(contentsOf: new, at: location.chord + 1)
        return new.map(\.id)
    }

    /// Spreads chords along a line, one after another (used for a suggested opening).
    @discardableResult
    mutating func fill(_ symbols: [String], inLine lineID: UUID) -> [UUID] {
        guard let index = lines.firstIndex(where: { $0.id == lineID }), !symbols.isEmpty else { return [] }
        let wordCount = lines[index].words.count
        let new = symbols.enumerated().map { k, symbol in
            PlacedChord(symbol: symbol, wordIndex: wordCount == 0 ? 0 : k * wordCount / symbols.count)
        }
        lines[index].chords.append(contentsOf: new)
        return new.map(\.id)
    }

    // MARK: Lines

    /// The lines with these IDs, in song order.
    func lines(withIDs ids: Set<UUID>) -> [LyricLine] {
        lines.filter { ids.contains($0.id) }
    }

    /// Pastes copies of lines (new IDs for the lines and their chords) at `index`.
    @discardableResult
    mutating func insertCopies(of copied: [LyricLine], at index: Int) -> [UUID] {
        let fresh = copied.map { line in
            var copy = line
            copy.id = UUID()
            copy.chords = line.chords.map { chord in
                var chord = chord
                chord.id = UUID()
                return chord
            }
            return copy
        }
        lines.insert(contentsOf: fresh, at: min(max(index, 0), lines.count))
        return fresh.map(\.id)
    }

    /// Deletes lines (the song always keeps at least one).
    mutating func removeLines(_ ids: Set<UUID>) {
        lines.removeAll { ids.contains($0.id) }
        if lines.isEmpty { lines = [LyricLine()] }
    }

    /// Moves the line at `from` so it ends up at `to` (an index in the list without it).
    mutating func moveLine(from: Int, to: Int) {
        guard lines.indices.contains(from) else { return }
        let line = lines.remove(at: from)
        lines.insert(line, at: min(max(to, 0), lines.count))
    }

    /// Adds an empty line at `index` and returns its ID.
    @discardableResult
    mutating func insertLine(at index: Int) -> UUID {
        let line = LyricLine()
        lines.insert(line, at: min(max(index, 0), lines.count))
        return line.id
    }

    /// Moves a line up (−1) or down (+1).
    mutating func moveLine(_ id: UUID, by offset: Int) {
        guard let from = lines.firstIndex(where: { $0.id == id }) else { return }
        let to = min(max(from + offset, 0), lines.count - 1)
        guard to != from else { return }
        let line = lines.remove(at: from)
        lines.insert(line, at: to)
    }

    /// Moves a line so it sits just before another one (drag and drop).
    mutating func moveLine(_ id: UUID, before targetID: UUID) {
        guard id != targetID, let from = lines.firstIndex(where: { $0.id == id }) else { return }
        let line = lines.remove(at: from)
        let to = lines.firstIndex(where: { $0.id == targetID }) ?? lines.count
        lines.insert(line, at: to)
    }

    /// The song's chords so far, for suggestions.
    var chordsForSuggestions: [(chord: Chord, beats: Int)] {
        playbackOrder.compactMap { placed in placed.chord.map { ($0, placed.beats) } }
    }

    mutating func remove(_ chordID: UUID) {
        guard let location = locate(chordID) else { return }
        lines[location.line].chords.remove(at: location.chord)
    }

    mutating func setBeats(_ beats: Int, for chordID: UUID) {
        guard let location = locate(chordID) else { return }
        lines[location.line].chords[location.chord].beats = max(1, beats)
    }

    // MARK: Timing (pushes)

    /// Timing choices offered for a chord (see `PlacedChord.offsetSixteenths`).
    /// Quarter-beat moves only make sense when the song is strummed in 16th notes.
    static let timingChoices: [TimingChoice] = [
        TimingChoice(offset: -8, title: "2 beats early"),
        TimingChoice(offset: -6, title: "1½ beats early"),
        TimingChoice(offset: -4, title: "1 beat early"),
        TimingChoice(offset: -3, title: "¾ beat early", needsSixteenths: true),
        TimingChoice(offset: -2, title: "½ beat early (push)"),
        TimingChoice(offset: -1, title: "¼ beat early", needsSixteenths: true),
        TimingChoice(offset: 0, title: "On the beat"),
        TimingChoice(offset: 1, title: "¼ beat late", needsSixteenths: true),
        TimingChoice(offset: 2, title: "½ beat late"),
        TimingChoice(offset: 4, title: "1 beat late"),
    ]

    /// "on the beat", "pushed ½ beat early", "1½ beats early", "¼ beat late"…
    static func timingName(_ sixteenths: Int) -> String {
        guard sixteenths != 0 else { return "on the beat" }
        if sixteenths == -2 { return "pushed ½ beat early" }
        let quarters = abs(sixteenths)
        let whole = quarters / 4
        let fraction = ["", "¼", "½", "¾"][quarters % 4]
        let amount = whole == 0 ? fraction : "\(whole)\(fraction)"
        let unit = quarters <= 4 ? "beat" : "beats"
        return "\(amount) \(unit) \(sixteenths < 0 ? "early" : "late")"
    }

    mutating func setOffset(_ sixteenths: Int, for chordID: UUID) {
        guard let location = locate(chordID) else { return }
        lines[location.line].chords[location.chord].offsetSixteenths = sixteenths
    }

    /// Whether a chord can move by this much without running into its neighbors.
    /// (The first chord of the song always starts it.)
    func canSetOffset(_ sixteenths: Int, for chordID: UUID) -> Bool {
        guard sixteenths != 0 else { return true }
        var copy = self
        copy.setOffset(sixteenths, for: chordID)
        guard let slot = copy.timeline().first(where: { $0.placed.id == chordID }) else { return false }
        return slot.index > 0 && abs(slot.start - (slot.nominalStart + Double(sixteenths) / 4)) < 1e-9
    }

    /// Moves every chord change in a line by the same amount (0 puts them back on the beat).
    mutating func setOffsets(_ sixteenths: Int, inLine lineID: UUID) {
        guard let index = lines.firstIndex(where: { $0.id == lineID }) else { return }
        for chord in lines[index].chords where sixteenths == 0 || canSetOffset(sixteenths, for: chord.id) {
            setOffset(sixteenths, for: chord.id)
        }
    }

    /// When each chord plays, in quarter notes: where its length puts it (`nominalStart`)
    /// and where it really starts after any push (`start`).
    func timeline() -> [(placed: PlacedChord, index: Int, nominalStart: Double, start: Double, end: Double)] {
        let order = playbackOrder
        var nominal: [Double] = []
        var time = 0.0
        for placed in order {
            nominal.append(time)
            time += Double(max(1, placed.beats))
        }
        let songEnd = time

        var starts: [Double] = []
        for (k, placed) in order.enumerated() {
            guard k > 0 else {
                starts.append(nominal[0])
                continue
            }
            let wanted = nominal[k] + Double(placed.offsetSixteenths) / 4
            // Stay at least half a beat after the previous chord and half a beat before this one ends.
            let earliest = starts[k - 1] + 0.5
            let latest = nominal[k] + Double(max(1, placed.beats)) - 0.5
            starts.append(min(max(wanted, earliest), latest))
        }
        return order.indices.map { k in
            (order[k], k, nominal[k], starts[k], k + 1 < order.count ? starts[k + 1] : songEnd)
        }
    }

    mutating func setDynamics(_ dynamics: Dynamics?, for chordID: UUID) {
        guard let location = locate(chordID) else { return }
        lines[location.line].chords[location.chord].dynamics = dynamics
    }

    mutating func setPattern(_ patternName: String?, for chordID: UUID) {
        guard let location = locate(chordID) else { return }
        lines[location.line].chords[location.chord].patternName = patternName
    }

    private func locate(_ chordID: UUID) -> (line: Int, chord: Int)? {
        for (lineIndex, line) in lines.enumerated() {
            if let chordIndex = line.chords.firstIndex(where: { $0.id == chordID }) {
                return (lineIndex, chordIndex)
            }
        }
        return nil
    }

    // MARK: - Playback

    /// The song's strumming: its main pattern, plus a change wherever a chord says so.
    /// Positions match `chordChart()` (each chord starts where the previous one ends).
    // MARK: - Chord bank

    /// How many times each chord is played (stops not counted).
    var chordCounts: [String: Int] {
        playbackOrder.filter { !$0.isRest }.reduce(into: [:]) { counts, placed in counts[placed.symbol, default: 0] += 1 }
    }

    /// Swaps one chord for another everywhere it's played, or only for the chords
    /// with these IDs. Returns how many changed.
    @discardableResult
    mutating func replaceChord(_ symbol: String, with newSymbol: String, only ids: Set<UUID>? = nil) -> Int {
        guard symbol != newSymbol else { return 0 }
        var changed = 0
        for l in lines.indices {
            for c in lines[l].chords.indices where lines[l].chords[c].symbol == symbol {
                if let ids, !ids.contains(lines[l].chords[c].id) { continue }
                lines[l].chords[c].symbol = newSymbol
                changed += 1
            }
        }
        return changed
    }

    /// Moves every chord up (or down) by some half steps: the whole song in a new key,
    /// spelled the way that key is (F#m in A major, Bb in F major).
    mutating func transposeChords(by semitones: Int) {
        var moved = self
        for l in moved.lines.indices {
            for c in moved.lines[l].chords.indices {
                guard let chord = moved.lines[l].chords[c].chord else { continue }      // stops stay
                moved.lines[l].chords[c].symbol = chord.transposed(by: semitones).guitarSymbol
            }
        }
        let flats = ChordSuggester.key(for: moved.chordsForSuggestions).prefersFlats
        for l in lines.indices {
            for c in lines[l].chords.indices {
                guard let chord = lines[l].chords[c].chord else { continue }
                lines[l].chords[c].symbol = chord.transposed(by: semitones).symbol(preferFlats: flats)
            }
        }
    }

    /// Where playback starts for "play from this line": the line's first chord (or stop),
    /// counting pushes, in quarter notes. A line with no chords, like a "Chorus" heading,
    /// starts at the next chord after it. Nil if nothing plays from there on.
    func startQuarter(ofLine lineID: UUID) -> Double? {
        guard let index = lines.firstIndex(where: { $0.id == lineID }) else { return nil }
        let fromHere = Set(lines[index...].flatMap { $0.chords.map(\.id) })
        return timeline().first { fromHere.contains($0.placed.id) }?.start
    }

    /// Turns slowing down across a line on or off.
    mutating func setRitardando(_ on: Bool, inLine lineID: UUID) {
        guard let index = lines.firstIndex(where: { $0.id == lineID }) else { return }
        lines[index].ritardando = on ? true : nil
    }

    func strumPlan(from patterns: [StrumPattern]) -> StrumPlan {
        var changes: [StrumPlan.Change] = []
        var volumes: [StrumPlan.VolumeChange] = []
        var ramps: [StrumPlan.TempoRamp] = []
        var time = 0.0
        for line in lines {
            let lineStart = time
            for placed in line.orderedChords where placed.chord != nil || placed.isRest {
                let length = Double(max(1, placed.beats))
                if let name = placed.patternName, let pattern = patterns.first(where: { $0.name == name }) {
                    changes.append(StrumPlan.Change(start: time, pattern: pattern))
                }
                if let dynamics = placed.dynamics {
                    volumes.append(StrumPlan.VolumeChange(start: time, dynamics: dynamics, end: time + length))
                }
                time += length
            }
            if line.ritardando == true, time > lineStart {
                ramps.append(StrumPlan.TempoRamp(start: lineStart, end: time))
            }
        }
        return StrumPlan(resolvedPattern(in: patterns), changes: changes, volumes: volumes, ramps: ramps)
    }

    /// The song as a chart in 4/4. Entry IDs match the indices of `playbackOrder`.
    func chordChart() -> ChordChart {
        var entries: [ChordChart.Entry] = []
        var notes: [Note] = []
        var time = 0.0

        // Pushed chords start early (or late), so use the real start times.
        for slot in timeline() {
            time = max(time, slot.end)
            guard let chord = slot.placed.chord else { continue }      // a stop: silence
            let duration = slot.end - slot.start
            // The ID is the chord's place in playbackOrder (stops have no entry: silence).
            entries.append(ChordChart.Entry(id: slot.index,
                                            start: slot.start,
                                            duration: duration,
                                            chord: chord,
                                            measureIndex: Int(slot.start / 4),
                                            beatInMeasure: slot.start.truncatingRemainder(dividingBy: 4) + 1,
                                            confidence: 1))
            // Chord tones as notes, so the key can be worked out.
            for pitchClass in chord.pitchClasses {
                notes.append(Note(midi: 60 + pitchClass.value, start: slot.start, duration: duration))
            }
            time = slot.end
        }

        let barCount = max(1, Int((time / 4).rounded(.up)))
        let measures = (0..<barCount).map {
            Measure(index: $0, start: Double($0) * 4, length: 4, beats: 4, beatType: 4)
        }
        let key = notes.isEmpty
            ? MusicalKey(tonic: PitchClass(0), isMinor: false)
            : KeyDetector.detect(in: Song(title: title, composer: nil, tempo: tempo,
                                          keyFifths: nil, keyMode: nil,
                                          measures: measures, notes: notes, writtenChords: []))

        return ChordChart(title: title,
                          key: key,
                          tempo: tempo,
                          measures: measures,
                          entries: entries,
                          source: .userSong)
    }
}

extension UserSong {
    /// A song-builder copy of a chart: chords in order (four bars per line, no lyrics),
    /// with its tempo and strumming, including any pattern changes.
    init(chart: ChordChart, tempo: Double, plan: StrumPlan) {
        self.init()
        title = chart.title
        self.tempo = min(max(tempo.rounded(), 40), 200)
        patternName = plan.base.name

        var byLine: [Int: [PlacedChord]] = [:]
        for entry in chart.entries {
            var placed = PlacedChord(symbol: entry.chord.symbol(preferFlats: chart.prefersFlats),
                                     wordIndex: 0,
                                     beats: max(1, Int(entry.duration.rounded())))
            // A change that starts inside this chord is moved to the start of the chord.
            if let change = plan.changes.last(where: { $0.start >= entry.start - 1e-6 && $0.start < entry.end - 1e-6 }) {
                placed.patternName = change.pattern.name
            }
            byLine[entry.measureIndex / 4, default: []].append(placed)
        }
        let filled = byLine.keys.sorted().compactMap { key -> LyricLine? in
            guard let chords = byLine[key], !chords.isEmpty else { return nil }
            return LyricLine(text: "", chords: chords)
        }
        lines = filled.isEmpty ? [LyricLine()] : filled
    }
}

/// One option in a chord's Timing menu.
nonisolated struct TimingChoice: Identifiable, Hashable, Sendable {
    /// In 16th notes (quarter beats): negative = early.
    var offset: Int
    var title: String
    /// Only offered when the song is strummed in 16th notes at that point.
    var needsSixteenths = false
    var isEnabled = true

    var id: Int { offset }
}
