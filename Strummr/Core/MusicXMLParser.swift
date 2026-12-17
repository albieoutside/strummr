//
//  MusicXMLParser.swift
//  Strummr
//
//  Reads uncompressed MusicXML (.musicxml / .xml) into a `Song`.
//  Handles multiple parts and staves, chords, backup/forward, ties,
//  tempo, key and time signatures, and printed chord symbols (<harmony>).
//

import Foundation

nonisolated enum MusicXMLError: LocalizedError, Equatable {
    case compressedFile
    case unreadable(String)
    case unsupportedFormat
    case noNotes

    var errorDescription: String? {
        switch self {
        case .compressedFile:
            "This is a compressed MusicXML file (.mxl). In MuseScore, use File → Export → MusicXML and choose “Uncompressed (.musicxml)”."
        case .unreadable(let reason):
            "Couldn’t read this file as XML: \(reason)"
        case .unsupportedFormat:
            "This file isn’t a partwise MusicXML score. Try re-exporting it from MuseScore."
        case .noNotes:
            "This score doesn’t contain any pitched notes."
        }
    }
}

nonisolated enum MusicXMLParser {
    static func parse(url: URL) throws -> Song {
        let data = try Data(contentsOf: url)
        var song = try parse(data: data)
        if song.title == "Untitled" {
            song.title = url.deletingPathExtension().lastPathComponent
        }
        return song
    }

    static func parse(data: Data) throws -> Song {
        // .mxl files are zip archives, which start with "PK".
        if data.starts(with: [0x50, 0x4B]) { throw MusicXMLError.compressedFile }

        let parser = XMLParser(data: data)
        let builder = TreeBuilder()
        parser.delegate = builder
        parser.shouldResolveExternalEntities = false

        guard parser.parse(), let root = builder.root else {
            throw MusicXMLError.unreadable(parser.parserError?.localizedDescription ?? "unknown error")
        }
        guard root.name == "score-partwise" else { throw MusicXMLError.unsupportedFormat }

        var reader = ScoreReader()
        return try reader.read(root)
    }
}

// MARK: - Tiny XML tree

/// A minimal element tree so the score can be walked in order.
nonisolated final class MXNode {
    let name: String
    let attributes: [String: String]
    var children: [MXNode] = []
    var text: String = ""

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    func child(_ name: String) -> MXNode? {
        children.first { $0.name == name }
    }

    func children(named name: String) -> [MXNode] {
        children.filter { $0.name == name }
    }

    func has(_ name: String) -> Bool {
        child(name) != nil
    }

    /// Follows a path like "pitch/step" and returns the trimmed text, if any.
    func string(_ path: String) -> String? {
        var node: MXNode? = self
        for component in path.split(separator: "/") {
            node = node?.child(String(component))
        }
        guard let value = node?.text.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        return value
    }

    func double(_ path: String) -> Double? {
        string(path).flatMap { Double($0) }
    }

    func int(_ path: String) -> Int? {
        double(path).map { Int($0.rounded()) }
    }
}

nonisolated private final class TreeBuilder: NSObject, XMLParserDelegate {
    private(set) var root: MXNode?
    private var stack: [MXNode] = []

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        let node = MXNode(name: elementName, attributes: attributeDict)
        if let parent = stack.last {
            parent.children.append(node)
        } else {
            root = node
        }
        stack.append(node)
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        if !stack.isEmpty { stack.removeLast() }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.text += string
    }
}

// MARK: - Score interpretation

nonisolated private struct ScoreReader {
    var measures: [Measure] = []
    var notes: [Note] = []
    var writtenChords: [WrittenChord] = []
    var tempo: Double?
    var keyFifths: Int?
    var keyMode: String?

    mutating func read(_ root: MXNode) throws -> Song {
        let title = root.string("work/work-title") ?? root.string("movement-title") ?? "Untitled"
        let composer = root.child("identification")?
            .children(named: "creator")
            .first(where: { $0.attributes["type"] == "composer" })?
            .text.trimmingCharacters(in: .whitespacesAndNewlines)

        for (partIndex, part) in root.children(named: "part").enumerated() {
            readPart(part, isFirstPart: partIndex == 0)
        }
        guard !notes.isEmpty else { throw MusicXMLError.noNotes }

        notes.sort { ($0.start, $0.midi) < ($1.start, $1.midi) }

        // Keep one printed chord per position (several parts may repeat them).
        var seenStarts = Set<Double>()
        let uniqueChords = writtenChords
            .sorted { $0.start < $1.start }
            .filter { seenStarts.insert($0.start).inserted }

        return Song(title: title,
                    composer: (composer?.isEmpty ?? true) ? nil : composer,
                    tempo: tempo ?? 120,
                    keyFifths: keyFifths,
                    keyMode: keyMode,
                    measures: measures,
                    notes: notes,
                    writtenChords: uniqueChords)
    }

    private mutating func readPart(_ part: MXNode, isFirstPart: Bool) {
        var divisions = 1.0
        var beats = 4
        var beatType = 4
        var measureStart = 0.0
        var openTies: [Int: Int] = [:]  // MIDI note → index in `notes`

        for (measureIndex, measureNode) in part.children(named: "measure").enumerated() {
            // Later parts line up with the measures found in the first part.
            if !isFirstPart, measureIndex < measures.count {
                measureStart = measures[measureIndex].start
            }

            var cursor = 0.0
            var furthest = 0.0
            var lastNoteStart = 0.0

            for element in measureNode.children {
                switch element.name {
                case "attributes":
                    if let value = element.double("divisions"), value > 0 { divisions = value }
                    if keyFifths == nil, let fifths = element.int("key/fifths") {
                        keyFifths = fifths
                        keyMode = element.string("key/mode")
                    }
                    if let b = element.int("time/beats"), let t = element.int("time/beat-type"), b > 0, t > 0 {
                        beats = b
                        beatType = t
                    }

                case "direction":
                    if tempo == nil { tempo = Self.readTempo(from: element) }

                case "sound":
                    if tempo == nil, let value = element.attributes["tempo"].flatMap({ Double($0) }) {
                        tempo = value
                    }

                case "backup":
                    cursor = max(0, cursor - (element.double("duration") ?? 0) / divisions)

                case "forward":
                    cursor += (element.double("duration") ?? 0) / divisions
                    furthest = max(furthest, cursor)

                case "harmony":
                    if let chord = Self.readChord(from: element) {
                        writtenChords.append(WrittenChord(start: measureStart + cursor, chord: chord))
                    }

                case "note":
                    // Grace and cue notes take up no time in the music.
                    if element.has("grace") || element.has("cue") { continue }

                    let duration = (element.double("duration") ?? 0) / divisions
                    let start: Double
                    if element.has("chord") {
                        start = lastNoteStart
                    } else {
                        start = cursor
                        cursor += duration
                        lastNoteStart = start
                    }
                    furthest = max(furthest, cursor)

                    guard let pitch = element.child("pitch"),
                          let step = pitch.string("step"),
                          let octave = pitch.int("octave"),
                          let natural = PitchClass(step: step) else { continue }  // rests, drums

                    let midi = (octave + 1) * 12 + natural.value + (pitch.int("alter") ?? 0)
                    let absoluteStart = measureStart + start
                    let tieTypes = element.children(named: "tie").compactMap { $0.attributes["type"] }

                    // A tied note continues the previous one instead of starting a new note.
                    if tieTypes.contains("stop"),
                       let index = openTies[midi],
                       abs(notes[index].end - absoluteStart) < 0.01 {
                        notes[index].duration += duration
                        if !tieTypes.contains("start") { openTies[midi] = nil }
                        continue
                    }

                    notes.append(Note(midi: midi, start: absoluteStart, duration: duration))
                    if tieTypes.contains("start") { openTies[midi] = notes.count - 1 }

                default:
                    break
                }
            }

            let beatLength = 4.0 / Double(beatType)
            var length = Double(beats) * beatLength
            var measureBeats = beats
            // Pickup measures are marked implicit and are shorter than the time signature.
            if measureNode.attributes["implicit"] == "yes", furthest > 0 {
                length = furthest
                measureBeats = max(1, Int((furthest / beatLength).rounded()))
            }

            if isFirstPart {
                measures.append(Measure(index: measureIndex,
                                        start: measureStart,
                                        length: length,
                                        beats: measureBeats,
                                        beatType: beatType))
            }
            measureStart += length
        }
    }

    private static func readTempo(from direction: MXNode) -> Double? {
        if let value = direction.child("sound")?.attributes["tempo"].flatMap({ Double($0) }) {
            return value
        }
        guard let metronome = direction.child("direction-type")?.child("metronome"),
              let perMinute = metronome.double("per-minute") else { return nil }
        // Convert to quarter-note BPM.
        let unit: [String: Double] = ["whole": 4, "half": 2, "quarter": 1, "eighth": 0.5, "16th": 0.25]
        var multiplier = unit[metronome.string("beat-unit") ?? "quarter"] ?? 1
        if metronome.has("beat-unit-dot") { multiplier *= 1.5 }
        return perMinute * multiplier
    }

    private static func readChord(from harmony: MXNode) -> Chord? {
        guard let step = harmony.string("root/root-step"),
              let root = PitchClass(step: step, alter: harmony.int("root/root-alter") ?? 0) else { return nil }

        let quality: ChordQuality
        switch harmony.string("kind") ?? "major" {
        case "none":
            return nil
        case "minor":
            quality = .minor
        case "major-minor":
            quality = .minorMajor7
        case "power":
            quality = .power5
        case "augmented":
            quality = .augmented
        case "diminished":
            quality = .diminished
        case "dominant", "augmented-seventh", "dominant-11th", "dominant-13th":
            quality = .dominant7
        case "dominant-ninth":
            quality = .dominant9
        case "major-seventh", "major-11th", "major-13th":
            quality = .major7
        case "major-ninth":
            quality = .major9
        case "minor-seventh", "minor-11th", "minor-13th":
            quality = .minor7
        case "minor-ninth":
            quality = .minor9
        case "diminished-seventh":
            quality = .diminished7
        case "half-diminished":
            quality = .halfDiminished7
        case "major-sixth":
            quality = .major6
        case "minor-sixth":
            quality = .minor6
        case "suspended-second":
            quality = .sus2
        case "suspended-fourth":
            quality = .sus4
        default:
            quality = .major
        }

        var bass: PitchClass? = nil
        if let bassStep = harmony.string("bass/bass-step") {
            bass = PitchClass(step: bassStep, alter: harmony.int("bass/bass-alter") ?? 0)
        }
        return Chord(root: root, quality: quality, bass: bass)
    }
}
