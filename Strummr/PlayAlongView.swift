//
//  PlayAlongView.swift
//  Strummr
//
//  The play-along screen: the song plays while the screen shows which chord to play.
//
//  Three levels:
//    Easy    the chord before, the chord now and the chord coming up, as shapes, beside
//            the lyrics (with every chord written above its word)
//    Medium  only the chord now, as a shape
//    Hard    only the chord's name
//
//  Pace slows the whole song down (or speeds it up) without changing the song's own
//  tempo, so you can play on Hard at half speed while you learn the changes. Tap any
//  line to start from there. The lyrics scroll along with the song.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - What to show

/// The song as the play-along screen needs it: what plays, the chords in order, and the
/// lines they sit on.
struct PlayAlongSheet {
    /// One chord to play, in playing order. `id` is its chart entry's ID (what the audio
    /// engine reports while it plays).
    struct Cue: Identifiable, Hashable {
        let id: Int
        let symbol: String
        let chord: Chord
        /// The row it sits on.
        let row: Int
    }

    /// Where a chord sits on a row: above a word (or at the end of the line).
    struct Slot: Hashable {
        let wordIndex: Int
        let cueID: Int
    }

    struct Row: Identifiable {
        let id: Int
        var words: [String]
        var slots: [Slot]
        /// Where playback starts when the row is tapped (nil = nothing plays from here).
        var start: Double?
        /// A line with no chords, like "Chorus".
        var isHeading: Bool
    }

    var title: String
    var chart: ChordChart
    var plan: StrumPlan
    var bpm: Double
    var capo: Int
    var cues: [Cue]
    var rows: [Row]
    var hasLyrics: Bool
}

extension PlayAlongSheet {
    /// A song from My Songs: its lyric lines, with each chord above its word.
    init(song: UserSong, plan: StrumPlan) {
        var rowOfChord: [UUID: Int] = [:]
        for (r, line) in song.lines.enumerated() {
            for placed in line.chords { rowOfChord[placed.id] = r }
        }
        var cues: [Cue] = []
        var cueOfChord: [UUID: Int] = [:]
        // Chart entry IDs are positions in playbackOrder (stops have no entry).
        for (index, placed) in song.playbackOrder.enumerated() {
            guard let chord = placed.chord else { continue }
            cues.append(Cue(id: index, symbol: placed.symbol, chord: chord, row: rowOfChord[placed.id] ?? 0))
            cueOfChord[placed.id] = index
        }
        let rows = song.lines.enumerated().map { r, line in
            Row(id: r,
                words: line.words,
                slots: line.orderedChords.compactMap { placed in
                    cueOfChord[placed.id].map { Slot(wordIndex: line.slot(for: placed), cueID: $0) }
                },
                start: song.startQuarter(ofLine: line.id),
                isHeading: line.chords.isEmpty)
        }
        self.init(title: song.title.isEmpty ? "Untitled Song" : song.title,
                  chart: song.chordChart(), plan: plan, bpm: song.tempo, capo: song.capo,
                  cues: cues, rows: rows, hasLyrics: true)
    }

    /// A chart with no lyrics (from sheet music or a recording): a row for every two bars.
    /// `chart` holds the shapes you play (with the capo on).
    init(title: String, chart: ChordChart, plan: StrumPlan, bpm: Double, capo: Int) {
        let barsPerRow = 2
        let cues = chart.entries.map {
            Cue(id: $0.id, symbol: $0.chord.guitarSymbol, chord: $0.chord, row: $0.measureIndex / barsPerRow)
        }
        let rowCount = (chart.measures.count + barsPerRow - 1) / barsPerRow
        let rows = (0..<rowCount).map { r in
            Row(id: r,
                words: [],
                slots: cues.filter { $0.row == r }.map { Slot(wordIndex: 0, cueID: $0.id) },
                start: chart.measures.indices.contains(r * barsPerRow) ? chart.measures[r * barsPerRow].start : nil,
                isHeading: false)
        }
        self.init(title: title, chart: chart, plan: plan, bpm: bpm, capo: capo,
                  cues: cues, rows: rows, hasLyrics: false)
    }
}

// MARK: - The screen

enum PlayAlongLevel: String, CaseIterable, Identifiable {
    case easy, medium, hard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .easy: "Easy"
        case .medium: "Medium"
        case .hard: "Hard"
        }
    }
}

struct PlayAlongView: View {
    let sheet: PlayAlongSheet

    @Environment(GuitarAudioEngine.self) private var audio
    @Environment(\.dismiss) private var dismiss
    @AppStorage("playAlongLevel") private var level: PlayAlongLevel = .easy
    /// Speed as a share of the song's tempo (1 = as written).
    @State private var pace = 1.0
    @State private var countIn = true
    /// The chord that will play first when you press Play (changes when you tap a line).
    @State private var firstCue = 0
    @State private var startQuarter: Double?
    @State private var width: CGFloat = 0

    private var isWide: Bool { width >= 760 }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if isWide {
                HStack(spacing: 0) {
                    lyrics
                    Divider()
                    chordPanel
                        .frame(width: 320)
                        .frame(maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    chordPanel
                        .frame(height: level == .hard ? 150 : (level == .easy ? 230 : 250))
                    Divider()
                    lyrics
                }
            }
            Divider()
            controls
        }
        .tanBackground()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task {
            while !Task.isCancelled {
                audio.tick()
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        .onAppear { keepScreenOn(true) }
        .onDisappear {
            audio.stop()
            keepScreenOn(false)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.bordered)
            .clipShape(Circle())
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close")

            VStack(alignment: .leading, spacing: 2) {
                Text(sheet.title)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text("\(Int((sheet.bpm * pace).rounded())) BPM"
                     + (abs(pace - 1) > 0.001 ? " · \(Int((pace * 100).rounded()))% pace" : "")
                     + (sheet.capo > 0 ? " · Capo \(sheet.capo)" : ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
            Picker("Level", selection: $level) {
                ForEach(PlayAlongLevel.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 260)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    // MARK: The chord to play

    /// Position in `sheet.cues` of the chord sounding now (nil when stopped or counting in).
    private var nowIndex: Int? {
        guard audio.isPlaying, !audio.isCountingIn, let id = audio.currentEntryID else { return nil }
        return sheet.cues.firstIndex { $0.id == id }
    }

    private func cue(at index: Int?) -> PlayAlongSheet.Cue? {
        guard let index, sheet.cues.indices.contains(index) else { return nil }
        return sheet.cues[index]
    }

    @ViewBuilder
    private var chordPanel: some View {
        let now = nowIndex
        // Before the song starts, show the first chord as the one coming up.
        let current = cue(at: now)
        let previous = cue(at: now.map { $0 - 1 })
        let next = cue(at: now.map { $0 + 1 } ?? firstCue)
        let status: String? = audio.isCountingIn ? "Get ready…" : (audio.isPlaying ? nil : "Press Play when you're ready")

        VStack(spacing: 10) {
            if let status {
                Text(status)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accentDeep)
            }
            switch level {
            case .easy:
                if isWide {
                    VStack(spacing: 14) {
                        PlayAlongChordCard(label: "Before", cue: previous, size: 92, isNow: false)
                        PlayAlongChordCard(label: "Now", cue: current, size: 170, isNow: true)
                        PlayAlongChordCard(label: current == nil ? "First" : "Next", cue: next, size: 120, isNow: false)
                    }
                } else {
                    HStack(alignment: .center, spacing: 14) {
                        PlayAlongChordCard(label: "Before", cue: previous, size: 74, isNow: false)
                        PlayAlongChordCard(label: "Now", cue: current, size: 132, isNow: true)
                        PlayAlongChordCard(label: current == nil ? "First" : "Next", cue: next, size: 92, isNow: false)
                    }
                }
            case .medium:
                PlayAlongChordCard(label: current == nil ? "First" : "Now", cue: current ?? next,
                                   size: isWide ? 220 : 170, isNow: current != nil)
            case .hard:
                Text((current ?? next)?.symbol ?? "–")
                    .font(.system(size: isWide ? 96 : 72, weight: .heavy, design: .rounded))
                    .foregroundStyle(current == nil ? Theme.ink.opacity(0.35) : Theme.accentDeep)
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .accessibilityLabel((current ?? next).map { "Chord \($0.symbol)" } ?? "No chord")
            }
        }
        .animation(.snappy(duration: 0.2), value: now)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Lyrics

    private var lyrics: some View {
        let nowCue = cue(at: nowIndex)
        let nowRow = nowCue?.row
        let playedIDs = Set(sheet.cues.prefix(nowIndex ?? 0).map(\.id))
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(sheet.rows) { row in
                        PlayAlongRowView(row: row,
                                         cues: sheet.cues,
                                         hasLyrics: sheet.hasLyrics,
                                         showNames: level == .easy,
                                         nowCueID: nowCue?.id,
                                         playedIDs: playedIDs,
                                         isNow: row.id == nowRow)
                            .id(row.id)
                            .contentShape(Rectangle())
                            .onTapGesture { start(fromRow: row) }
                    }
                }
                .padding()
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: nowRow) { _, row in
                guard let row else { return }
                withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(row, anchor: .center) }
            }
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                Button {
                    togglePlayback()
                } label: {
                    Label(audio.isPlaying ? "Stop" : "Play",
                          systemImage: audio.isPlaying ? "stop.fill" : "play.fill")
                        .frame(minWidth: 70)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.space, modifiers: [])
                .disabled(sheet.cues.isEmpty)

                Toggle("Count-in", isOn: $countIn)
                    .toggleStyle(.switch)
                    .fixedSize()

                Spacer(minLength: 0)

                if abs(pace - 1) > 0.001 {
                    Button("Full speed") {
                        pace = 1
                        restartAtPace()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            HStack(spacing: 10) {
                Text("Pace")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Image(systemName: "tortoise").foregroundStyle(.secondary)
                Slider(value: $pace, in: 0.4...1.2, step: 0.05, onEditingChanged: { editing in
                    if !editing { restartAtPace() }
                })
                Image(systemName: "hare").foregroundStyle(.secondary)
                Text("\(Int((pace * 100).rounded()))%")
                    .monospacedDigit()
                    .frame(width: 48, alignment: .trailing)
            }
        }
        .padding()
    }

    // MARK: Playback

    private func togglePlayback() {
        if audio.isPlaying {
            audio.stop()
        } else {
            play(from: startQuarter, countIn: countIn)
        }
    }

    private func start(fromRow row: PlayAlongSheet.Row) {
        guard let quarter = row.start else { return }
        startQuarter = quarter
        firstCue = sheet.cues.firstIndex { $0.row >= row.id } ?? 0
        play(from: quarter, countIn: countIn)
    }

    /// A new pace takes effect where the song is now (no count-in in the middle).
    private func restartAtPace() {
        guard audio.isPlaying, let quarter = audio.currentEvent?.quarter else { return }
        play(from: quarter, countIn: false)
    }

    private func play(from quarter: Double?, countIn: Bool) {
        audio.play(chart: sheet.chart,
                   capo: sheet.capo,
                   plan: sheet.plan,
                   bpm: sheet.bpm * pace,
                   fromQuarter: quarter,
                   countIn: countIn)
    }

    private func keepScreenOn(_ on: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = on
        #endif
    }
}

// MARK: - Pieces

/// A chord shape with its name, for the Easy and Medium levels.
struct PlayAlongChordCard: View {
    let label: String
    let cue: PlayAlongSheet.Cue?
    /// Height of the shape.
    let size: CGFloat
    let isNow: Bool

    var body: some View {
        VStack(spacing: 6) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isNow ? Theme.accentDeep : .secondary)
                .textCase(.uppercase)
            Text(cue?.symbol ?? "–")
                .font(.system(size: max(15, size * 0.17), weight: .bold, design: .rounded))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Group {
                if let cue, let voicing = GuitarVoicings.voicing(for: cue.chord) {
                    FretboardDiagram(voicing: voicing)
                        .foregroundStyle(Theme.ink)
                } else {
                    Color.clear
                }
            }
            .frame(width: size * 0.8, height: size)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16)
            .fill(isNow && cue != nil ? Theme.accent.opacity(0.16) : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16)
            .strokeBorder(isNow && cue != nil ? Theme.accent : Theme.line.opacity(0.7), lineWidth: isNow ? 2 : 1))
        .opacity(isNow || cue == nil ? 1 : 0.6)
        .id(cue?.id)
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(cue.map { $0.chord.spokenName } ?? "none")")
    }
}

/// One line of the song: words with chords above them (names on Easy, dots otherwise).
struct PlayAlongRowView: View {
    let row: PlayAlongSheet.Row
    let cues: [PlayAlongSheet.Cue]
    let hasLyrics: Bool
    let showNames: Bool
    let nowCueID: Int?
    let playedIDs: Set<Int>
    let isNow: Bool

    var body: some View {
        Group {
            if row.isHeading {
                HStack(spacing: 8) {
                    Text(row.words.joined(separator: " "))
                        .font(.headline)
                        .foregroundStyle(Theme.accentDeep)
                    if row.start != nil {
                        Image(systemName: "play.circle")
                            .foregroundStyle(Theme.accentDeep.opacity(0.7))
                    }
                }
                .padding(.top, 8)
            } else if hasLyrics {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(0...row.words.count, id: \.self) { index in
                        let marks = row.slots.filter { $0.wordIndex == index }
                        if index < row.words.count || !marks.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    ForEach(marks, id: \.cueID) { mark($0.cueID) }
                                }
                                .frame(minHeight: 20, alignment: .bottomLeading)
                                Text(index < row.words.count ? row.words[index] : " ")
                                    .font(.title3)
                                    .foregroundStyle(Theme.ink)
                            }
                        }
                    }
                }
                .padding(10)
            } else {
                // A chart with no lyrics: just its chords, in order.
                HStack(spacing: 8) {
                    ForEach(row.slots, id: \.cueID) { mark($0.cueID) }
                }
                .frame(minHeight: 28)
                .padding(10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(isNow ? Theme.accent.opacity(0.12) : Color.clear))
        .animation(.easeInOut(duration: 0.2), value: isNow)
    }

    /// A chord over a word: its name (Easy) or a dot (Medium, Hard). The one playing now
    /// is filled in; ones already played fade.
    @ViewBuilder
    private func mark(_ cueID: Int) -> some View {
        let isNowChord = cueID == nowCueID
        let played = playedIDs.contains(cueID)
        if showNames, let cue = cues.first(where: { $0.id == cueID }) {
            Text(cue.symbol)
                .font(.subheadline.weight(.bold))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(isNowChord ? Theme.accent : Theme.accent.opacity(0.14)))
                .foregroundStyle(isNowChord ? Color.white : Theme.accentDeep)
                .opacity(played && !isNowChord ? 0.45 : 1)
        } else {
            Circle()
                .fill(isNowChord ? Theme.accent : Theme.accentDeep.opacity(played ? 0.2 : 0.45))
                .frame(width: isNowChord ? 12 : 8, height: isNowChord ? 12 : 8)
                .frame(height: 20)
        }
    }
}
