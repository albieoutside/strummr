//
//  SongChartView.swift
//  Strummr
//
//  Shows a song as a guitar chord chart: key and tempo, capo and
//  beginner controls, play-along with strumming patterns (which can change at
//  any bar), chord diagrams, and the chords bar by bar. Any chart can be saved
//  to My Songs to edit it in the song builder.
//

import SwiftUI

struct SongChartView: View {
    let chart: ChordChart

    @State private var capo: Int
    @State private var beginnerChords = false
    @State private var selectedChord: Chord?

    @Environment(GuitarAudioEngine.self) private var audio   // shared with the whole app (see ContentView)
    @State private var tempo: Double
    @State private var pattern: StrumPattern = .oldFaithful
    /// Strum changes by bar: from this bar on, use this pattern.
    @State private var patternChanges: [Int: StrumPattern] = [:]
    @State private var countIn = true
    @State private var showingPlayAlong = false
    @State private var savedSongTitle: String?
    @Environment(SongStore.self) private var store

    init(chart: ChordChart) {
        self.chart = chart
        _capo = State(initialValue: CapoAdvisor.best(for: chart).capo)
        _tempo = State(initialValue: min(max(chart.tempo.rounded(), 40), 200))
        // A recording that sounds fingerpicked (or like one strum per chord) starts
        // with a pattern played that way.
        if let style = chart.playingStyle {
            _pattern = State(initialValue: style.suggestedPattern(bpm: chart.tempo))
        }
    }

    /// The chords as they sound (optionally simplified).
    private var soundingChart: ChordChart {
        beginnerChords ? chart.simplified() : chart
    }

    /// The shapes you actually finger with the capo on.
    private var shapeChart: ChordChart {
        soundingChart.transposed(by: -capo)
    }

    private var suggestion: CapoSuggestion {
        CapoAdvisor.best(for: soundingChart)
    }

    /// The main pattern plus any changes set on bars.
    private var plan: StrumPlan {
        let measures = chart.measures
        let changes = patternChanges.compactMap { index, pattern -> StrumPlan.Change? in
            guard measures.indices.contains(index) else { return nil }
            return StrumPlan.Change(start: measures[index].start, pattern: pattern)
        }
        return StrumPlan(pattern, changes: changes)
    }

    /// The pattern in use right now while playing, otherwise the main one.
    private var shownPattern: StrumPattern {
        guard audio.isPlaying, let event = audio.currentEvent else { return pattern }
        return plan.pattern(at: event.quarter)
    }

    private var playingMeasure: Int? {
        audio.isPlaying ? audio.currentEvent?.measureIndex : nil
    }

    private func name(_ chord: Chord) -> String {
        capo == 0 ? chord.symbol(preferFlats: chart.prefersFlats) : chord.guitarSymbol
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    controls
                    playback
                    chordShelf
                    measureGrid
                }
                .padding()
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .tanBackground()
            .onChange(of: playingMeasure) { _, measure in
                guard let measure else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(measure, anchor: .center)
                }
            }
        }
        .navigationTitle(chart.title)
        #if os(iOS)
        .fullScreenCover(isPresented: $showingPlayAlong) {
            PlayAlongView(sheet: PlayAlongSheet(title: chart.title, chart: shapeChart, plan: plan,
                                                bpm: tempo, capo: capo))
                .environment(audio)
        }
        #else
        .sheet(isPresented: $showingPlayAlong) {
            PlayAlongView(sheet: PlayAlongSheet(title: chart.title, chart: shapeChart, plan: plan,
                                                bpm: tempo, capo: capo))
                .environment(audio)
                .frame(minWidth: 900, minHeight: 640)
        }
        #endif
        .task {
            // Keep the playhead in sync with the audio.
            while !Task.isCancelled {
                audio.tick()
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        .onChange(of: capo) { restartIfPlaying() }
        .onChange(of: beginnerChords) { restartIfPlaying() }
        .onChange(of: pattern) { restartIfPlaying() }
        .onChange(of: patternChanges) { restartIfPlaying() }
        // Render the song's notes ahead of time so Play starts right away.
        .task(id: capo) { audio.warmUp(chart: shapeChart, capo: capo) }
        .onDisappear { audio.stop() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Save to My Songs", systemImage: "square.and.arrow.down") {
                    saveAsSong()
                }
            }
        }
        .alert("Saved to My Songs", isPresented: showingSaved) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("“\(savedSongTitle ?? "")” is in My Songs. Open it there to fix chords, add lyrics or change the strum.")
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(chart.title)
                .font(.largeTitle.bold())
                .foregroundStyle(Theme.ink)
            HStack(spacing: 16) {
                Label(chart.key.name, systemImage: "music.note")
                Label("\(Int(chart.tempo.rounded())) BPM", systemImage: "metronome")
                Label(sourceLabel.text, systemImage: sourceLabel.symbol)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    private var sourceLabel: (text: String, symbol: String) {
        switch chart.source {
        case .writtenInScore: ("Chords from score", "doc.text")
        case .detected: ("Chords detected", "waveform")
        case .recording: ("Chords heard in the recording", "ear")
        case .userSong: ("Your song", "music.note.list")
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 20) {
                Picker("Capo", selection: $capo) {
                    ForEach(0...7, id: \.self) { fret in
                        Text(fret == 0 ? "No capo" : "Capo \(fret)").tag(fret)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()

                Toggle("Beginner chords", isOn: $beginnerChords)
                    .toggleStyle(.switch)
                    .fixedSize()
            }

            if suggestion.capo != capo {
                Button {
                    capo = suggestion.capo
                } label: {
                    Label(suggestionText, systemImage: "wand.and.stars")
                }
                .buttonStyle(.bordered)
            } else {
                Label(capo == 0 ? "Easiest shapes, no capo needed" : "Capo \(capo) gives the easiest shapes",
                      systemImage: "checkmark.seal.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color(red: 0.25, green: 0.5, blue: 0.25))
            }

            if capo > 0 {
                Text("Chord names below are the shapes you play with the capo on fret \(capo). It still sounds in \(chart.key.name).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var suggestionText: String {
        let shapes = suggestion.shapes.prefix(4).map(\.guitarSymbol).joined(separator: " ")
        return suggestion.capo == 0
            ? "Easier with no capo: \(shapes)"
            : "Easier with capo \(suggestion.capo): \(shapes)"
    }

    private var playback: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Play along")
                    .font(.title3.bold())
                Spacer()
                Button {
                    audio.stop()
                    showingPlayAlong = true
                } label: {
                    Label("Full screen", systemImage: "music.note.list")
                }
                .buttonStyle(.bordered)
                .help("A full-screen view of the chords to play, with Easy, Medium and Hard levels")
            }

            HStack(spacing: 16) {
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

                PatternMenu(selection: $pattern)

                Toggle("Count-in", isOn: $countIn)
                    .toggleStyle(.switch)
                    .fixedSize()
            }

            HStack(spacing: 10) {
                Image(systemName: "tortoise")
                    .foregroundStyle(.secondary)
                Slider(value: $tempo, in: 40...200, step: 1, onEditingChanged: { editing in
                    if !editing { restartIfPlaying() }
                })
                .frame(maxWidth: 320)
                Image(systemName: "hare")
                    .foregroundStyle(.secondary)
                Text("\(Int(tempo)) BPM")
                    .monospacedDigit()
                    .frame(width: 76, alignment: .trailing)
                if Int(tempo) != Int(chart.tempo.rounded()) {
                    Button("Reset") {
                        tempo = min(max(chart.tempo.rounded(), 40), 200)
                        restartIfPlaying()
                    }
                    .buttonStyle(.borderless)
                }
            }

            StrumPatternView(pattern: shownPattern,
                             activeSlot: audio.isPlaying ? audio.currentEvent?.slot : nil)

            if let style = chart.playingStyle, style != .strummed {
                Label("Sounds \(style == .fingerpicked ? "fingerpicked" : "like one strum per chord"), so it starts on “\(style.suggestedPattern(bpm: chart.tempo).name)”. Pick any pattern you like.",
                      systemImage: style == .fingerpicked ? "hand.point.up.left" : "hand.draw")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if !patternChanges.isEmpty {
                HStack(spacing: 10) {
                    Label("Strum changes at bar \(patternChanges.keys.sorted().map { "\($0 + 1)" }.joined(separator: ", "))",
                          systemImage: "arrow.triangle.branch")
                    Button("Clear") { patternChanges = [:] }
                        .buttonStyle(.borderless)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }

            if audio.isCountingIn {
                Text("Get ready…")
                    .font(.headline)
                    .foregroundStyle(.tint)
            }
            if let error = audio.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var chordShelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Chords in this song")
                    .font(.title3.bold())
                Text("Tap to hear")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(shapeChart.uniqueChords, id: \.self) { chord in
                        ChordDiagramView(name: name(chord),
                                         chord: chord,
                                         highlighted: chord == selectedChord || chord == currentChord)
                            .onTapGesture { tapChord(chord) }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var currentChord: Chord? {
        audio.isPlaying ? audio.currentEvent?.chord : nil
    }

    private var measureGrid: some View {
        let shapes = shapeChart
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Chart")
                    .font(.title3.bold())
                Text(playFromHereHint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                ForEach(shapes.measures, id: \.index) { measure in
                    MeasureCell(number: measure.index + 1,
                                items: shapes.entries(inMeasure: measure.index).map {
                                    MeasureCell.Item(id: $0.id, name: name($0.chord), chord: $0.chord)
                                },
                                selectedChord: selectedChord,
                                isCurrent: playingMeasure == measure.index,
                                patternChange: patternChanges[measure.index],
                                onSelect: tapChord,
                                onPlayFromHere: { play(from: measure.index, countIn: countIn) },
                                onSetPattern: { patternChanges[measure.index] = $0 })
                        .id(measure.index)
                }
            }
        }
    }

    private var playFromHereHint: String {
        #if os(macOS)
        return "Right-click a bar to play from there or change the strum"
        #else
        return "Long-press a bar to play from there or change the strum"
        #endif
    }

    // MARK: - Actions

    private func tapChord(_ chord: Chord) {
        selectedChord = (selectedChord == chord) ? nil : chord
        audio.strum(chord, capo: capo)
    }

    private func togglePlayback() {
        if audio.isPlaying {
            audio.stop()
        } else {
            play(from: 0, countIn: countIn)
        }
    }

    private func play(from measure: Int, countIn: Bool) {
        audio.play(chart: shapeChart,
                   capo: capo,
                   plan: plan,
                   bpm: tempo,
                   fromMeasure: measure,
                   countIn: countIn)
    }

    private var showingSaved: Binding<Bool> {
        Binding(get: { savedSongTitle != nil },
                set: { if !$0 { savedSongTitle = nil } })
    }

    /// Copies the chart into My Songs with the current tempo and strumming. With a capo
    /// on, it keeps the shapes you play and the capo, so it sounds the same.
    private func saveAsSong() {
        var song = UserSong(chart: shapeChart, tempo: tempo, plan: plan)
        song.capo = capo
        store.add(song)
        savedSongTitle = song.title
    }

    /// When a setting changes mid-song, pick up again from the current bar.
    private func restartIfPlaying() {
        guard audio.isPlaying else { return }
        play(from: audio.currentEvent?.measureIndex ?? 0, countIn: false)
    }
}

/// One bar of the chart.
struct MeasureCell: View {
    struct Item: Identifiable {
        var id: Int
        var name: String
        var chord: Chord
    }

    let number: Int
    let items: [Item]
    let selectedChord: Chord?
    let isCurrent: Bool
    /// The strum switches to this pattern at this bar.
    var patternChange: StrumPattern? = nil
    let onSelect: (Chord) -> Void
    let onPlayFromHere: () -> Void
    var onSetPattern: (StrumPattern?) -> Void = { _ in }

    @Environment(PatternStore.self) private var patterns

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("\(number)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(isCurrent ? Theme.accent : Color.secondary)
                if let patternChange {
                    Label(patternChange.name, systemImage: "hand.draw.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.accentDeep)
                        .lineLimit(1)
                }
            }
            HStack(spacing: 6) {
                if items.isEmpty {
                    Text("–")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                ForEach(items) { item in
                    Text(item.name)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(item.chord == selectedChord ? Theme.accent.opacity(0.25) : Color.clear)
                        )
                        .onTapGesture { onSelect(item.chord) }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isCurrent ? Theme.accent.opacity(0.18) : Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isCurrent ? Theme.accent : Theme.line.opacity(0.7),
                              lineWidth: isCurrent ? 2 : 1)
        )
        .contextMenu {
            Button("Play from bar \(number)", systemImage: "play.fill", action: onPlayFromHere)
            Menu("Strum from bar \(number)", systemImage: "hand.draw") {
                Button {
                    onSetPattern(nil)
                } label: {
                    if patternChange == nil {
                        Label("Keep the same strum", systemImage: "checkmark")
                    } else {
                        Text("Keep the same strum")
                    }
                }
                Divider()
                ForEach(patterns.all) { pattern in
                    Button {
                        onSetPattern(pattern)
                    } label: {
                        if pattern.id == patternChange?.id {
                            Label(pattern.name, systemImage: "checkmark")
                        } else {
                            Text(pattern.name)
                        }
                    }
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        if let song = try? SampleSong.load() {
            SongChartView(chart: ChordAnalyzer().analyze(song))
        }
    }
    .environment(PatternStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("preview-patterns.json")))
    .environment(GuitarAudioEngine())
    .environment(SongStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("preview-songs.json")))
}
