//
//  ChordProText.swift
//  Strummr
//
//  Lyrics with chords as plain text, ChordPro style: the chord goes in brackets
//  right before the word it's played on.
//
//      [G]Strumming on a [Em]summer night [C]
//
//  A bracket on its own between two words means the chord sits between them.
//  Used when you copy lines (so you can paste them into Notes, Messages…) and
//  when you paste a chord sheet from another app.
//
//  It also reads the other common layout, chords on their own line above the lyrics:
//
//      Dmaj7                    Bm7
//      I was never good at half a glass,
//
//  Each chord goes on the word it sits above. Two chords on a line get a bar each;
//  three get a bar, then half a bar each (like "Em7 … A7sus4 A"); four get half a bar
//  each. Write "A:3" to give a chord an exact number of beats. Section names
//  ("Verse 1", "Chorus") stay as lines.
//
//  Extra lines a sheet can use (all optional):
//      Title: Not a Little          the song's name
//      Tempo: 125 BPM               its speed
//      Count:  1  &  2  &  3  &  4  &
//      Strum:  D     D  U     U  D  U
//                                   the strumming from the next chord on (also a preset's
//                                   name, or steps in a row: D U X g -; X = mute, g = ghost;
//                                   for fingerpicking B b 3 2 1 P = bass, other bass,
//                                   strings 3–1, pinch)
//      Volume: soft                 soft, medium, loud or build, from the next chord on
//      N.C.                         a stop (silence), like any chord
//  Notes in parentheses after a chord: (once) or (hit) = one strum, (ring) or (hold) = one
//  strum left ringing, (stop) or (silence) = one strum, then a beat of silence,
//  (build) = a crescendo, (soft) / (loud). Other notes are ignored.
//

import Foundation
import Observation
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

nonisolated enum ChordProText {
    // MARK: Lines → text

    static func text(for lines: [LyricLine]) -> String {
        lines.map(text(for:)).joined(separator: "\n")
    }

    static func text(for line: LyricLine) -> String {
        let words = line.words
        var tokens: [String] = []
        for index in 0...words.count {
            if index > 0, index < words.count {
                tokens += line.chords(at: index, betweenWords: true).map { "[\($0.symbol)]" }
            }
            let onWord = line.chords(at: index, betweenWords: false).map { "[\($0.symbol)]" }.joined()
            if index < words.count {
                tokens.append(onWord + words[index])
            } else if !onWord.isEmpty {
                // End of the line (or a line with no words): one token per chord.
                tokens += line.chords(at: index, betweenWords: false).map { "[\($0.symbol)]" }
            }
        }
        return tokens.joined(separator: " ")
    }

    // MARK: Text → lines

    /// A whole chord sheet: its lines, plus a title and tempo if it gives them.
    nonisolated struct Sheet: Sendable {
        var title: String?
        var tempo: Double?
        /// From "Capo: 2" or {capo: 2}.
        var capo: Int?
        var lines: [LyricLine] = []
        /// Strumming patterns the sheet spelled out (chords refer to them by name).
        var patterns: [StrumPattern] = []

        /// Points chords at the names their patterns were saved under.
        mutating func renamePatterns(_ names: [String: String]) {
            for l in lines.indices {
                for c in lines[l].chords.indices {
                    if let old = lines[l].chords[c].patternName, let new = names[old] {
                        lines[l].chords[c].patternName = new
                    }
                }
            }
        }
    }

    /// Reads plain lyrics or a chord sheet (chords in brackets, or chords above the lyrics).
    /// Brackets that aren't chords (like "[Chorus]") stay in the text; blank lines and
    /// ChordPro directives like "{title: …}" don't become lines.
    static func lines(from text: String) -> [LyricLine] {
        sheet(from: text).lines
    }

    static func sheet(from text: String) -> Sheet {
        let rows = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\t", with: "    ")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var reader = SheetReader()
        var index = 0
        while index < rows.count {
            let row = rows[index]
            let trimmed = row.trimmingCharacters(in: .whitespaces)
            index += 1
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("#") { continue }          // a ChordPro comment

            if let info = metadata(trimmed) {
                switch info.key {
                case "title" where !info.value.isEmpty: reader.sheet.title = info.value
                case "tempo": reader.sheet.tempo = number(in: info.value) ?? reader.sheet.tempo
                case "capo":
                    if let fret = Int(info.value.filter(\.isNumber)), (0...11).contains(fret) { reader.sheet.capo = fret }
                case "count": reader.countRow = row
                case "strum": reader.readStrum(row: row, value: info.value)
                case "volume": reader.pending.dynamics = Dynamics(word: info.value)
                default: break
                }
                continue
            }
            if trimmed.hasPrefix("{") {
                // Sections ({start_of_verse: Verse 1}) become heading lines; Strummr's own
                // x_strummr_… directives set the strumming, volume and so on.
                if let heading = reader.readDirective(trimmed) {
                    reader.sheet.lines.append(LyricLine(text: heading))
                }
                continue
            }

            if let chords = chordTokens(in: row) {
                // Chords above a lyric line, or on their own (an instrumental line).
                var chordLine: LyricLine
                if index < rows.count, isLyric(rows[index]) {
                    chordLine = Self.line(chords: chords, over: rows[index])
                    index += 1
                } else {
                    chordLine = Self.line(chords: chords, over: "")
                }
                reader.finish(&chordLine, notes: chords.map { $0.notes })
                reader.sheet.lines.append(chordLine)
                continue
            }

            var plain = Self.line(from: row)
            reader.finish(&plain, notes: [])
            if plain.chords.isEmpty, plain.words.count <= 4 {
                reader.lastHeading = plain.text.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            }
            reader.sheet.lines.append(plain)
        }
        return reader.sheet
    }

    /// Keeps track of the strumming and volume a sheet asks for while it's read.
    nonisolated private struct SheetReader {
        var sheet = Sheet()
        /// The latest "Count:" row, waiting for its "Strum:" row.
        var countRow: String?
        /// The latest section name ("Verse 1"), for naming patterns.
        var lastHeading: String?
        /// The pattern the current section strums with (nil = the song's main pattern).
        var currentPattern: String?
        var pending = Pending()

        nonisolated struct Pending {
            var patternName: String?
            var dynamics: Dynamics?
            /// After a one-strum chord, go back to this pattern on the next chord.
            var restorePattern: String?
            /// After a softer chord, go back to this volume on the next chord.
            var restoreDynamics: Dynamics?
        }

        // Strummr's ChordPro extensions ({x_strummr_…}). Section-level settings last
        // until the next section starts; line-level ones apply to the next line only.
        /// The section's pattern, one step per 8th note, waiting for its first chord.
        var sectionSteps: [StrumDirection?]?
        var sectionStyle: String?
        var halfTime = false
        var needsPattern = false
        /// 1 = a chord per bar, 2 = the chord changes on beat 3.
        var chordsPerBar: Int?
        /// The section's volume, for chords marked one step softer.
        var currentDynamics: Dynamics = .medium
        var next = LineDirectives()

        nonisolated struct LineDirectives {
            var holds: [String] = []
            var softChords: [String] = []
            var ritardando = false
            var singleStrums = false
            var fadeAfter = false

            var isEmpty: Bool {
                holds.isEmpty && softChords.isEmpty && !ritardando && !singleStrums && !fadeAfter
            }
        }

        /// Reads a {…} directive. Returns a heading to add as a line (for sections and
        /// comments), or nil.
        mutating func readDirective(_ trimmed: String) -> String? {
            var inside = trimmed.dropFirst()
            if inside.hasSuffix("}") { inside = inside.dropLast() }
            let parts = inside.split(separator: ":", maxSplits: 1)
            guard let first = parts.first else { return nil }
            let name = first.trimmingCharacters(in: .whitespaces).lowercased()
            let value = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            let isOn = ["true", "yes", "on", "1"].contains(value.lowercased())

            func section(_ fallback: String) -> String {
                let heading = value.isEmpty ? fallback : value
                lastHeading = heading
                sectionSteps = nil
                sectionStyle = nil
                halfTime = false
                chordsPerBar = nil
                return heading
            }

            switch name {
            case "start_of_verse", "sov": return section("Verse")
            case "start_of_chorus", "soc": return section("Chorus")
            case "start_of_bridge", "sob": return section("Bridge")
            case _ where name.hasPrefix("start_of_"):
                return section(name.dropFirst("start_of_".count).replacingOccurrences(of: "_", with: " ").capitalized)
            case "comment", "c", "comment_italic", "ci", "comment_box", "cb", "highlight":
                return value.isEmpty ? nil : value

            case "x_strummr_style":
                sectionStyle = value.lowercased()
                needsPattern = true
            case "x_strummr_pattern":
                if let steps = ChordProText.strummrSteps(value) {
                    sectionSteps = steps
                    needsPattern = true
                }
            case "x_strummr_chords_per_bar":
                if let count = Int(value), (1...4).contains(count) { chordsPerBar = count }
            case "x_strummr_dynamics":
                if let dynamics = Dynamics(word: value) {
                    pending.dynamics = dynamics
                    currentDynamics = dynamics
                }
            case "x_strummr_feel":
                halfTime = value.lowercased().contains("half")
                if sectionSteps != nil { needsPattern = true }
            case "x_strummr_hold": next.holds.append(value)
            case "x_strummr_soft_chord": next.softChords.append(value)
            case "x_strummr_ritardando": next.ritardando = isOn
            case "x_strummr_single_strums": next.singleStrums = isOn
            case "x_strummr_fade_after": next.fadeAfter = isOn
            default: break      // {define:…}, {key:…}, {artist:…} and the rest
            }
            return nil
        }

        /// Turns the section's x_strummr_pattern (and feel) into a pattern for its first chord.
        private mutating func resolveSectionPattern() {
            needsPattern = false
            if var steps = sectionSteps {
                var perQuarter = 2
                switch steps.count {
                case 16: perQuarter = 4
                case 4: steps = steps.flatMap { [$0, nil] }      // quarter notes
                default: break
                }
                let length = 4 * perQuarter
                if steps.count < length { steps += Array(repeating: nil, count: length - steps.count) }
                if steps.count > length { steps = Array(steps.prefix(length)) }
                // Half-time: every step lasts twice as long, so a bar's pattern takes two bars.
                if halfTime { steps = steps.flatMap { [$0, nil] } }
                use(StrumPattern(name: "Imported", steps: steps, stepsPerQuarter: perQuarter))
            } else if sectionStyle?.contains("pick") == true {
                use(.simplePicking)
            }
        }

        mutating func readStrum(row: String, value: String) {
            defer { countRow = nil }
            if let preset = StrumPattern.presets.first(where: { $0.name.caseInsensitiveCompare(value) == .orderedSame }) {
                pending.patternName = preset.name
                currentPattern = preset.name
                return
            }
            guard let pattern = ChordProText.pattern(strumRow: row, countRow: countRow) else { return }
            use(pattern)
        }

        /// Plays this pattern from the next chord on: a built-in one if it matches, one the
        /// sheet already used, or a new one named after the song and section.
        private mutating func use(_ found: StrumPattern) {
            var pattern = found
            if let preset = StrumPattern.presets.first(where: {
                $0.steps == pattern.steps && $0.stepsPerQuarter == pattern.stepsPerQuarter
            }) {
                pending.patternName = preset.name
                currentPattern = preset.name
                return
            }
            if let existing = sheet.patterns.first(where: {
                $0.steps == pattern.steps && $0.stepsPerQuarter == pattern.stepsPerQuarter
            }) {
                pending.patternName = existing.name
                currentPattern = existing.name
                return
            }
            let part = lastHeading ?? "Part \(sheet.patterns.count + 1)"
            var name = "\(sheet.title ?? "Imported") · \(part)"
            if sheet.patterns.contains(where: { $0.name == name }) { name += " \(sheet.patterns.count + 1)" }
            pattern.name = name
            sheet.patterns.append(pattern)
            pending.patternName = name
            currentPattern = name
        }

        /// Applies waiting strum/volume changes and the notes after each chord.
        mutating func finish(_ line: inout LyricLine, notes: [[String]]) {
            if needsPattern, line.chords.contains(where: { !$0.isRest }) { resolveSectionPattern() }
            if let chordsPerBar {
                for c in line.chords.indices where !line.chords[c].isRest {
                    line.chords[c].beats = max(1, 4 / chordsPerBar)
                }
            }
            var result: [PlacedChord] = []
            let ordered = line.chords
            for (k, original) in ordered.enumerated() {
                var chord = original
                if chord.isRest {
                    result.append(chord)
                    continue
                }
                if let restore = pending.restorePattern {
                    if chord.patternName == nil { chord.patternName = restore }
                    pending.restorePattern = nil
                }
                if let name = pending.patternName {
                    chord.patternName = name
                    pending.patternName = nil
                }
                if let restore = pending.restoreDynamics {
                    if chord.dynamics == nil { chord.dynamics = restore }
                    pending.restoreDynamics = nil
                }
                if let dynamics = pending.dynamics {
                    chord.dynamics = dynamics
                    pending.dynamics = nil
                }

                let said = (k < notes.count ? notes[k] : []).joined(separator: " ").lowercased()
                if said.contains("build") || said.contains("cresc") {
                    chord.dynamics = .build
                } else if said.contains("soft") || said.contains("quiet") {
                    chord.dynamics = .soft
                } else if said.contains("loud") || said.contains("full") {
                    chord.dynamics = .loud
                }
                let stops = said.contains("stop") || said.contains("silence")
                let single = stops || ["once", "hit", "ring", "hold"].contains { said.contains($0) }
                if single {
                    chord.patternName = StrumPattern.wholeNotes.name
                    pending.restorePattern = currentPattern ?? StrumPattern.oldFaithful.name
                }
                if stops, chord.beats > 1 { chord.beats -= 1 }
                result.append(chord)
                if stops {
                    result.append(PlacedChord(symbol: PlacedChord.restSymbol, wordIndex: chord.wordIndex, beats: 1,
                                              betweenWords: chord.betweenWords))
                }
            }
            applyLineDirectives(to: &result)
            line.chords = result
            if next.ritardando, !result.isEmpty { line.ritardando = true }
            next = LineDirectives()
        }

        /// x_strummr_hold / soft_chord / single_strums / fade_after on the line's chords.
        private mutating func applyLineDirectives(to chords: inout [PlacedChord]) {
            let played = chords.indices.filter { !chords[$0].isRest }
            let back = currentPattern ?? StrumPattern.oldFaithful.name
            let single = StrumPattern.wholeNotes.name
            func matches(_ chord: PlacedChord, _ symbols: [String]) -> Bool {
                symbols.contains { symbol in
                    symbol == chord.symbol || (Chord(symbol: symbol).map { $0 == chord.chord } ?? false)
                }
            }
            /// After a chord that plays differently, the next one goes back to normal.
            func restorePattern(after position: Int) {
                if position + 1 < played.count {
                    if chords[played[position + 1]].patternName == nil { chords[played[position + 1]].patternName = back }
                } else {
                    pending.restorePattern = back
                }
            }

            if next.singleStrums, let first = played.first {
                // One strum on every chord: one strum a bar, plus one at each chord change.
                chords[first].patternName = single
                pending.restorePattern = back
            }
            for (position, index) in played.enumerated() where matches(chords[index], next.holds) {
                // One strum, left to ring for a whole bar.
                chords[index].beats = 4
                chords[index].patternName = single
                restorePattern(after: position)
            }
            for (position, index) in played.enumerated() where matches(chords[index], next.softChords) {
                chords[index].dynamics = (chords[index].dynamics ?? currentDynamics).softer
                if position + 1 < played.count {
                    if chords[played[position + 1]].dynamics == nil { chords[played[position + 1]].dynamics = currentDynamics }
                } else {
                    pending.restoreDynamics = currentDynamics
                }
            }
            // With chords per bar set, each line fills whole bars (the last chord rings on).
            if chordsPerBar != nil, let last = played.last {
                let total = chords.reduce(0) { $0 + max(1, $1.beats) }
                if total % 4 != 0 { chords[last].beats += 4 - total % 4 }
            }
            if next.fadeAfter, let last = played.last {
                // Let the last chord ring out for another bar before the next section.
                chords[last].patternName = single
                chords[last].beats += 4
                pending.restorePattern = back
            }
        }
    }

    /// A row that can sit under a line of chords.
    private static func isLyric(_ row: String) -> Bool {
        let trimmed = row.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && !trimmed.hasPrefix("{") && !trimmed.contains("[")
            && metadata(trimmed) == nil && chordTokens(in: row) == nil
    }

    /// "Title: …", "Tempo: 70 BPM", "70 BPM", "Count: …", "Strum: …", "Volume: …",
    /// "{title: …}", "{tempo: …}". "Key:" and "Capo:" lines are read and skipped.
    private static func metadata(_ trimmed: String) -> (key: String, value: String)? {
        let lower = trimmed.lowercased()
        if trimmed.hasPrefix("{"), trimmed.hasSuffix("}"), let colon = trimmed.firstIndex(of: ":") {
            let key = trimmed[trimmed.index(after: trimmed.startIndex)..<colon]
                .trimmingCharacters(in: .whitespaces).lowercased()
            let value = trimmed[trimmed.index(after: colon)..<trimmed.index(before: trimmed.endIndex)]
                .trimmingCharacters(in: .whitespaces)
            switch key {
            case "title", "t": return ("title", value)
            case "tempo": return ("tempo", value)
            case "capo": return ("capo", value)
            default: return nil
            }
        }
        let prefixes = [("title:", "title"), ("tempo:", "tempo"), ("bpm:", "tempo"), ("count:", "count"),
                        ("strum:", "strum"), ("volume:", "volume"), ("dynamics:", "volume"),
                        ("key:", "key"), ("capo:", "capo")]
        for (prefix, key) in prefixes where lower.hasPrefix(prefix) {
            return (key, String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces))
        }
        if lower.hasSuffix("bpm"), lower.split(separator: " ").count <= 3, number(in: lower) != nil {
            return ("tempo", trimmed)
        }
        return nil
    }

    /// The first number in the text, as a tempo Strummr can play (40–240 BPM).
    private static func number(in text: String) -> Double? {
        var digits = ""
        for character in text {
            if character.isNumber || (character == "." && !digits.isEmpty) {
                digits.append(character)
            } else if !digits.isEmpty {
                break
            }
        }
        guard let value = Double(digits) else { return nil }
        return min(max(value, 40), 240)
    }

    /// One chord on a chord-only row.
    nonisolated struct ChordToken: Sendable {
        var symbol: String
        var column: Int
        /// From "A:3" (nil = worked out from how many chords share the line).
        var beats: Int?
        /// Notes in parentheses right after it, like "once" or "let ring".
        var notes: [String] = []
    }

    /// The chords on a chord-only row, with the column each one starts at; nil if the row
    /// has anything that isn't a chord. Dashes, arrows and bars between chords are fine.
    static func chordTokens(in row: String) -> [ChordToken]? {
        // Take out notes in parentheses, remembering where each one was. Parentheses
        // attached to a chord name, like "Bm(maj7)", are part of the chord.
        var depth = 0
        var cleaned = ""
        var notes: [(text: String, column: Int)] = []
        var current = ""
        var noteStart = 0
        var previous: Character = " "
        var attached = 0
        for (column, character) in row.enumerated() {
            defer { previous = character }
            if depth == 0, character == "(", !previous.isWhitespace {
                attached += 1
                cleaned.append(character)
                continue
            }
            if attached > 0, character == ")" {
                attached -= 1
                cleaned.append(character)
                continue
            }
            if character == "(" {
                if depth == 0 { noteStart = column; current = "" }
                depth += 1
                cleaned.append(" ")
                continue
            }
            if character == ")", depth > 0 {
                depth -= 1
                if depth == 0 { notes.append((current, noteStart)) }
                cleaned.append(" ")
                continue
            }
            if depth > 0 { current.append(character) }
            cleaned.append(depth > 0 ? " " : character)
        }

        let separators: Set<String> = ["-", "–", "—", "→", "->", "|", "/", "||"]
        var tokens: [ChordToken] = []
        for word in words(in: cleaned) where !separators.contains(word.text) {
            var symbol = word.text
            var beats: Int?
            if let colon = symbol.lastIndex(of: ":"), let count = Int(symbol[symbol.index(after: colon)...]) {
                beats = max(1, count)
                symbol = String(symbol[..<colon])
            }
            guard Chord(symbol: symbol) != nil || PlacedChord.isRestSymbol(symbol) else { return nil }
            tokens.append(ChordToken(symbol: PlacedChord.isRestSymbol(symbol) ? PlacedChord.restSymbol : symbol,
                                     column: word.column, beats: beats))
        }
        guard !tokens.isEmpty else { return nil }
        for note in notes {
            let owner = tokens.lastIndex { $0.column < note.column } ?? 0
            tokens[owner].notes.append(note.text)
        }
        return tokens
    }

    /// A strumming pattern from a "Strum:" row — lined up under a "Count:" row if there
    /// is one, otherwise one step per symbol (D U X g, and - or . for a rest).
    static func pattern(strumRow: String, countRow: String?) -> StrumPattern? {
        let strums = Array(words(in: strumRow).dropFirst())        // drop "Strum:"
        let step = stepSymbol

        var steps: [StrumDirection?]
        var perQuarter: Int
        if let countRow {
            let counts = Array(words(in: countRow).dropFirst())    // drop "Count:"
            guard !counts.isEmpty else { return nil }
            steps = counts.map { count in
                let match = strums.min { abs($0.column - count.column) < abs($1.column - count.column) }
                guard let match, abs(match.column - count.column) <= 1, let direction = step(match.text) else { return nil }
                return direction
            }
            let labels = Set(counts.map { $0.text })
            perQuarter = labels.contains("e") || labels.contains("a") ? 4 : (labels.contains("&") ? 2 : 1)
        } else {
            var parsed: [StrumDirection?] = []
            for item in strums {
                guard let direction = step(item.text) else { return nil }
                parsed.append(direction)
            }
            steps = parsed
            perQuarter = steps.count == 4 ? 1 : (steps.count > 8 ? 4 : 2)
        }
        guard steps.contains(where: { $0 != nil }) else { return nil }

        // Quarter notes become 8ths with rests in between.
        if perQuarter == 1 {
            steps = steps.flatMap { [$0, nil] }
            perQuarter = 2
        }
        // Fill out to whole beats (4 to 8 counts).
        let beats = min(max(Int((Double(steps.count) / Double(perQuarter)).rounded(.up)), 4), 8)
        let target = beats * perQuarter
        if steps.count < target { steps += Array(repeating: nil, count: target - steps.count) }
        if steps.count > target { steps = Array(steps.prefix(target)) }
        return StrumPattern(name: "Imported", steps: steps, stepsPerQuarter: perQuarter)
    }

    /// One strum or pick from its letter: D U X g - (and B b 5 4 3 2 1 P for picking).
    /// nil = not a step; .some(nil) = a rest.
    static func stepSymbol(_ text: String) -> StrumDirection?? {
        switch text {
        case "D", "d", "↓", "V", "v": .some(.down)
        case "U", "u", "↑": .some(.up)
        case "X", "x", "✕", "×": .some(.mute)
        case "g", "G", "(D)", "(d)", "gh": .some(.ghost)
        case "-", ".", "·", "_", "–": .some(nil)
        // Fingerpicking: B = bass, b = other bass, 5 4 3 2 1 = strings, P = pinch.
        case "B", "T": .some(.bass)
        case "b", "t": .some(.altBass)
        case "5": .some(.string5)
        case "4": .some(.string4)
        case "3": .some(.string3)
        case "2": .some(.string2)
        case "1": .some(.string1)
        case "P", "p": .some(.pinch)
        default: nil
        }
    }

    /// Steps from an x_strummr_pattern: "D - D U - U D U" for strumming, or fingers on
    /// strings for picking: "T:root i:G m:B i:G T:D i:G m:B i:G" (T = thumb, i/m/a =
    /// fingers; root = the chord's lowest note, E A D G B e = strings 6 to 1, or their
    /// numbers). Two picks joined with "+" are a pinch. nil if a step can't be read.
    static func strummrSteps(_ value: String) -> [StrumDirection?]? {
        var steps: [StrumDirection?] = []
        for token in value.split(whereSeparator: \.isWhitespace).map(String.init) {
            if token.contains("+") {
                steps.append(.pinch)
                continue
            }
            if let colon = token.firstIndex(of: ":") {
                let string = String(token[token.index(after: colon)...])
                switch string {
                case "root", "Root", "bass", "Bass", "r", "R", "E", "6": steps.append(.bass)
                case "A", "a", "5": steps.append(.string5)
                case "D", "d", "4": steps.append(.string4)
                case "G", "g", "3": steps.append(.string3)
                case "B", "2": steps.append(.string2)
                case "e", "1": steps.append(.string1)
                case "alt", "Alt": steps.append(.altBass)
                default: return nil
                }
                continue
            }
            guard let step = stepSymbol(token) else { return nil }
            steps.append(step)
        }
        return steps.contains { $0 != nil } ? steps : nil
    }

    /// The words on a row and the column each one starts at.
    private static func words(in row: String) -> [(text: String, column: Int)] {
        var result: [(text: String, column: Int)] = []
        var current = ""
        var start = 0
        for (column, character) in row.enumerated() {
            if character.isWhitespace {
                if !current.isEmpty {
                    result.append((current, start))
                    current = ""
                }
            } else {
                if current.isEmpty { start = column }
                current.append(character)
            }
        }
        if !current.isEmpty { result.append((current, start)) }
        return result
    }

    /// Puts each chord on the word it sits above (past the last word = end of the line).
    private static func line(chords: [ChordToken], over lyric: String) -> LyricLine {
        let lyricWords = words(in: lyric)
        let lengths = barLengths(for: chords.count)
        let placed = chords.enumerated().map { k, chord in
            let index = lyricWords.firstIndex { chord.column < $0.column + $0.text.count } ?? lyricWords.count
            return PlacedChord(symbol: chord.symbol, wordIndex: index, beats: chord.beats ?? lengths[k])
        }
        return LyricLine(text: lyricWords.map { $0.text }.joined(separator: " "), chords: placed)
    }

    /// How many beats each chord on a line gets: 1 or 2 chords → a bar each,
    /// 3 → a bar then half a bar each, 4 or more → half a bar each.
    static func barLengths(for count: Int) -> [Int] {
        switch count {
        case 0: []
        case 1: [4]
        case 2: [4, 4]
        case 3: [4, 2, 2]
        default: Array(repeating: 2, count: count)
        }
    }

    static func line(from row: String) -> LyricLine {
        var words: [String] = []
        var chords: [PlacedChord] = []
        var pendingGap: [String] = []        // standalone chords waiting for the next word

        for token in row.split(whereSeparator: \.isWhitespace).map(String.init) {
            let (symbols, word) = split(token)
            if word.isEmpty {
                pendingGap += symbols
                continue
            }
            // Chords written on their own before this word sit in the gap before it
            // (or on the word itself at the start of the line).
            for symbol in pendingGap {
                chords.append(PlacedChord(symbol: symbol, wordIndex: words.count, betweenWords: !words.isEmpty))
            }
            pendingGap = []
            for symbol in symbols {
                chords.append(PlacedChord(symbol: symbol, wordIndex: words.count))
            }
            words.append(word)
        }
        // Chords after the last word go at the end of the line.
        for symbol in pendingGap {
            chords.append(PlacedChord(symbol: symbol, wordIndex: words.count))
        }
        return LyricLine(text: words.joined(separator: " "), chords: chords)
    }

    /// "[G][D/F#]sum[C]mer" → (["G", "D/F#", "C"], "summer"). Brackets that aren't chords stay as text.
    private static func split(_ token: String) -> (symbols: [String], word: String) {
        var symbols: [String] = []
        var word = ""
        var rest = Substring(token)
        while let open = rest.firstIndex(of: "[") {
            word += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "]") else { break }
            let inside = String(rest[rest.index(after: open)..<close])
            if Chord(symbol: inside) != nil {
                symbols.append(inside)
            } else if PlacedChord.isRestSymbol(inside) {
                symbols.append(PlacedChord.restSymbol)
            } else {
                word += rest[open...close]
            }
            rest = rest[rest.index(after: close)...]
        }
        word += rest
        return (symbols, word)
    }
}

/// Lines you've copied in the song builder, with their chords, beats and timing.
/// Kept while the app is open, so you can paste them into another song too.
@MainActor
@Observable
final class LineClipboard {
    static let shared = LineClipboard()

    private(set) var lines: [LyricLine] = []

    func copy(_ lines: [LyricLine]) {
        self.lines = lines
        SystemClipboard.copy(ChordProText.text(for: lines))
    }
}

/// The phone's / Mac's clipboard (plain text).
@MainActor
enum SystemClipboard {
    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    static func text() -> String? {
        #if os(iOS)
        UIPasteboard.general.string
        #elseif os(macOS)
        NSPasteboard.general.string(forType: .string)
        #else
        nil
        #endif
    }

    static var hasText: Bool {
        #if os(iOS)
        UIPasteboard.general.hasStrings
        #else
        text()?.isEmpty == false
        #endif
    }
}

extension Dynamics {
    /// "soft", "p", "quiet", "medium", "mf", "loud", "f", "full", "build", "cresc".
    nonisolated init?(word: String) {
        let text = word.lowercased().trimmingCharacters(in: .whitespaces)
        switch text {
        case "very soft", "pp", "ppp", "quietest", "very quiet": self = .verySoft
        case "soft", "p", "quiet": self = .soft
        case "medium", "mf", "mp", "normal": self = .medium
        case "loud", "f", "full": self = .loud
        case "very loud", "ff", "fff", "loudest": self = .veryLoud
        case "build", "cresc", "cresc.", "crescendo": self = .build
        default: return nil
        }
    }
}
