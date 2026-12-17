//
//  SongBuilderView.swift
//  Strummr
//
//  Write your own song: type lyrics, then drag chords onto the words or into the
//  gaps between them (or tap a chord, then tap a spot). Hold a line's ≡ handle and
//  slide it to move it; copy, paste and duplicate lines (chords included) from the
//  ⋯ menu, or tap Select to work on several lines at once. Turn on Chord ideas and pick a feel (happy, sad, dreamy,
//  epic) for suggestions after any chord. The Bars tab shows every bar's strums;
//  tap a chord there (or long-press it anywhere) to push it half a beat early or
//  put it back on the beat. Tap a placed chord to hear it,
//  drag it to move it, right-click / long-press to change its length, switch the
//  strumming pattern from that chord on, or remove it.
//  Press Play to strum through the song at your tempo and strumming pattern(s).
//

import SwiftUI

struct SongBuilderView: View {
    @Environment(SongStore.self) private var store
    @Environment(PatternStore.self) private var patterns

    @State private var song: UserSong
    @State private var mode: Mode
    @State private var armedSymbol: String?
    @State private var palette: [String]
    @State private var paletteQuery = ""
    @State private var showingLibrary = false
    @State private var countIn = true
    @Environment(GuitarAudioEngine.self) private var audio   // shared with the whole app (see ContentView)
    /// The chord you last tapped or placed; ideas are shown for it.
    @State private var selectedChordID: UUID?
    /// The line being held and slid, if any.
    @State private var drag: LineDrag?
    @State private var lineFrames: [UUID: CGRect] = [:]
    @State private var liftTick = 0
    /// Lines ticked in Select mode (nil = not selecting).
    @State private var selection: Set<UUID>?
    /// A short message at the bottom ("Copied 2 lines").
    @State private var notice: String?
    @State private var noticeTask: Task<Void, Never>?
    /// The chord bank: beside the lines on a wide screen, pulled up as a panel on iPhone.
    @State private var bankVisible = true
    @State private var showingBankSheet = false
    @State private var width: CGFloat = 0
    /// The last swap or key change from the chord bank, so it can be undone and redone.
    @State private var bankUndo: BankUndo?
    @State private var showingPlayAlong = false

    private static let linesSpace = "lines"
    private static let rowSpacing: CGFloat = 12
    @FocusState private var focusedLine: UUID?

    enum Mode: Hashable {
        case lyrics, chords, bars
    }

    /// "N.C." is a stop: silence for as long as it lasts.
    static let starterChords = ["G", "C", "D", "Em", "Am", "F", "A", "E", "Dm", "Cadd9", PlacedChord.restSymbol]

    init(song: UserSong) {
        _song = State(initialValue: song)
        let hasLyrics = song.lines.contains { !$0.text.isEmpty }
        _mode = State(initialValue: hasLyrics ? .chords : .lyrics)
        var seen = Set<String>()
        _palette = State(initialValue: (song.usedSymbols + Self.starterChords).filter { seen.insert($0).inserted })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    TextField("Song title", text: $song.title)
                        .font(.largeTitle.bold())
                        .textFieldStyle(.plain)
                        .foregroundStyle(Theme.ink)

                    playbackCard

                    Picker("Mode", selection: $mode) {
                        Label("Write lyrics", systemImage: "pencil").tag(Mode.lyrics)
                        Label("Add chords", systemImage: "guitars").tag(Mode.chords)
                        Label("Bars", systemImage: "metronome").tag(Mode.bars)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    switch mode {
                    case .lyrics: lyricsEditor
                    case .chords: chordsEditor
                    case .bars: barsEditor
                    }
                }
                .padding()
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            // Don't scroll while a line is being slid around.
            .scrollDisabled(drag != nil)

            if showsBankSidebar {
                Divider()
                chordBank
                    .frame(width: 300)
                    .background(Theme.card.opacity(0.55))
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            }
            .sheet(isPresented: $showingBankSheet) {
                chordBank
                    .tanBackground()
                    .presentationDetents([.fraction(0.45), .large])
                    // Keep writing behind it: tap a chord here, then a word there.
                    .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.45)))
                    .presentationDragIndicator(.visible)
            }

            if selection != nil {
                selectionBar
            } else if mode == .chords {
                ChordPalette(symbols: palette,
                             armedSymbol: $armedSymbol,
                             query: $paletteQuery,
                             onTapChord: tapPaletteChord,
                             onOpenLibrary: { showingLibrary = true })
            }
        }
        .tanBackground()
        .overlay(alignment: .bottom) {
            if let notice {
                Text(notice)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Theme.ink.opacity(0.85)))
                    .padding(.bottom, 110)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        #if os(iOS)
        .fullScreenCover(isPresented: $showingPlayAlong) {
            PlayAlongView(sheet: PlayAlongSheet(song: song, plan: plan))
                .environment(audio)
        }
        #else
        .sheet(isPresented: $showingPlayAlong) {
            PlayAlongView(sheet: PlayAlongSheet(song: song, plan: plan))
                .environment(audio)
                .frame(minWidth: 900, minHeight: 640)
        }
        #endif
        .toolbar {
            if mode != .lyrics {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if isWide {
                            withAnimation(.snappy) { bankVisible.toggle() }
                        } else {
                            showingBankSheet = true
                        }
                    } label: {
                        Label("Song chords", systemImage: "rectangle.stack")
                    }
                    .help("The chords in this song: hear, place and try others")
                }
            }
            if mode != .bars {
                ToolbarItem(placement: .primaryAction) {
                    Button(selection == nil ? "Select" : "Done") {
                        withAnimation { selection = selection == nil ? [] : nil }
                    }
                }
            }
        }
        .onChange(of: mode) { selection = nil }
        .sensoryFeedback(.impact(weight: .medium), trigger: liftTick)
        .sensoryFeedback(.selection, trigger: drag.map(targetIndex))
        .navigationTitle(song.title.isEmpty ? "Untitled Song" : song.title)
        .onChange(of: song) { store.update(song) }
        // Render this song's notes ahead of time so Play starts right away.
        .task(id: song.usedSymbols + ["capo \(song.capo)"]) {
            audio.warmUp(chords: song.usedSymbols.compactMap { Chord(symbol: $0) }, capo: song.capo)
        }
        .task {
            while !Task.isCancelled {
                audio.tick()
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        .onDisappear { audio.stop() }
        .sheet(isPresented: $showingLibrary) {
            NavigationStack {
                ChordLibraryView(onPick: { chord in
                    addToPalette(chord.guitarSymbol)
                    armedSymbol = chord.guitarSymbol
                })
                .environment(audio)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingLibrary = false }
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 720, minHeight: 560)
            #endif
        }
    }

    // MARK: - Playback

    private var playbackCard: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                .disabled(song.playbackOrder.isEmpty)

                Button {
                    audio.stop()
                    showingPlayAlong = true
                } label: {
                    Label("Play along", systemImage: "music.note.list")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(song.playbackOrder.isEmpty)
                .help("A full-screen view of the chords to play, with Easy, Medium and Hard levels")

                PatternMenu(selection: patternBinding)

                Toggle("Count-in", isOn: $countIn)
                    .toggleStyle(.switch)
                    .fixedSize()

                Spacer()

                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Image(systemName: "tortoise").foregroundStyle(.secondary)
                Slider(value: $song.tempo, in: 40...200, step: 1)
                    .frame(maxWidth: 300)
                Image(systemName: "hare").foregroundStyle(.secondary)
                Text("\(Int(song.tempo)) BPM")
                    .monospacedDigit()
                    .frame(width: 76, alignment: .trailing)

                // The chords are the shapes you play; a capo makes them sound higher.
                Picker("Capo", selection: capoBinding) {
                    Text("No capo").tag(0)
                    ForEach(1...9, id: \.self) { fret in
                        Text("Capo \(fret)").tag(fret)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .help("Play the same shapes with a capo: the song sounds higher")
            }

            // Only this strip follows the playhead, so the rest of the screen doesn't
            // redraw on every strum.
            LivePatternStrip(plan: plan, mainPattern: currentPattern)

            if plan.hasChanges {
                Label(changesSummary, systemImage: "arrow.triangle.branch")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if !song.playbackOrder.isEmpty {
                Text(changeHint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }

    /// The song's main pattern, looking in your custom patterns too.
    private var currentPattern: StrumPattern {
        song.resolvedPattern(in: patterns.all)
    }

    /// Main pattern plus any changes set on chords.
    private var plan: StrumPlan {
        song.strumPlan(from: patterns.all)
    }

    private var changesSummary: String {
        let names = plan.changes.map(\.pattern.name)
        var seen = Set<String>()
        let unique = names.filter { seen.insert($0).inserted }
        return "Strum changes \(names.count) time\(names.count == 1 ? "" : "s"): \(unique.joined(separator: ", "))"
    }

    private var changeHint: String {
        #if os(macOS)
        return "Right-click a chord to change the strum from there."
        #else
        return "Long-press a chord to change the strum from there."
        #endif
    }

    private var patternBinding: Binding<StrumPattern> {
        Binding(get: { currentPattern },
                set: { newValue in
                    song.patternName = newValue.name
                    if audio.isPlaying { audio.stop() }
                })
    }

    private var summary: String {
        let count = song.playbackOrder.count
        let bars = Int((Double(song.totalBeats) / 4).rounded(.up))
        return count == 0 ? "No chords yet" : "\(count) chord\(count == 1 ? "" : "s") · \(bars) bar\(bars == 1 ? "" : "s")"
    }

    /// Each placed chord's place in playing order (= the chart entry ID that lights it up).
    private var playIndices: [UUID: Int] {
        Dictionary(uniqueKeysWithValues: song.playbackOrder.enumerated().map { ($1.id, $0) })
    }

    /// Changing the capo stops playback (the notes all change).
    private var capoBinding: Binding<Int> {
        Binding(get: { song.capo },
                set: { fret in
                    audio.stop()
                    song.capo = fret
                })
    }

    /// Plays from the start of a line to the end of the song (with the count-in, if on).
    private func play(fromLine lineID: UUID) {
        guard let quarter = song.startQuarter(ofLine: lineID) else { return }
        audio.play(chart: song.chordChart(),
                   capo: song.capo,
                   plan: plan,
                   bpm: song.tempo,
                   fromQuarter: quarter,
                   countIn: countIn)
    }

    private func togglePlayback() {
        if audio.isPlaying {
            audio.stop()
        } else {
            audio.play(chart: song.chordChart(),
                       capo: song.capo,
                       plan: plan,
                       bpm: song.tempo,
                       countIn: countIn)
        }
    }

    // MARK: - Lyrics mode

    private var lyricsEditor: some View {
        VStack(alignment: .leading, spacing: Self.rowSpacing) {
            ForEach($song.lines) { $line in
                draggableRow(line.id) {
                    HStack(spacing: 8) {
                        leadingControl(for: line)

                        TextField("Type a line of lyrics…", text: $line.text)
                            .textFieldStyle(.plain)
                            .font(.title3)
                            .focused($focusedLine, equals: line.id)
                            .onSubmit { insertLine(after: line.id) }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line.opacity(0.7)))

                        LineMenu(actions: lineActions(for: line), insertLabel: "Insert line")
                    }
                }
            }

            Button {
                insertLine(after: song.lines.last?.id)
            } label: {
                Label("Add line", systemImage: "plus")
            }
            .buttonStyle(.bordered)

            Text("Press Return for a new line. Hold ≡ and slide to move a line. The ⋯ menu inserts a forgotten line, and copies, pastes or duplicates lines (chords come along). Leave a line empty for an instrumental part. When you're done, switch to **Add chords**.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .coordinateSpace(.named(Self.linesSpace))
    }

    private func insertLine(after id: UUID?) {
        let newLine = LyricLine()
        if let id, let index = song.lines.firstIndex(where: { $0.id == id }) {
            song.lines.insert(newLine, at: index + 1)
        } else {
            song.lines.append(newLine)
        }
        focusedLine = newLine.id
    }

    private func removeLine(_ id: UUID) {
        guard song.lines.count > 1 else { return }
        song.lines.removeAll { $0.id == id }
    }

    // MARK: - Chords mode

    private var chordsEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            ideasBar

            Text(LocalizedStringKey(armedSymbol.map { "Tap a word, or the space between two words, to place **\($0)**." }
                 ?? "Drag a chord from the bottom onto a word or between two words, or tap a chord and then tap a spot."))
                .font(.footnote)
                .foregroundStyle(.secondary)

            if let mood = song.mood, song.playbackOrder.isEmpty {
                SuggestionStrip(title: "Start with", mood: mood,
                                suggestions: ChordSuggester.openingIdeas(for: mood),
                                onPick: startWith)
            }

            let playIndices = self.playIndices
            let timing = TimingHelper(song: song, plan: plan)
            ForEach(song.lines) { line in
                draggableRow(line.id) {
                HStack(alignment: .top, spacing: 6) {
                leadingControl(for: line)
                    .padding(.top, 6)
                LyricChordLine(line: line,
                               isArmed: armedSymbol != nil,
                               playIndices: playIndices,
                               selectedChordID: selectedChordID,
                               actions: lineActions(for: line),
                               onDrop: { payload, wordIndex, between in
                                   handleDrop(payload, lineID: line.id, wordIndex: wordIndex, betweenWords: between)
                               },
                               onTapSpot: { wordIndex, between in
                                   placeArmed(lineID: line.id, wordIndex: wordIndex, betweenWords: between)
                               },
                               onPlay: { placed in
                                   selectedChordID = placed.id
                                   play(placed.symbol)
                               },
                               onSetBeats: { placed, beats in song.setBeats(beats, for: placed.id) },
                               onSetPattern: { placed, name in song.setPattern(name, for: placed.id) },
                               timingChoices: timing.choices(for:),
                               onSetOffset: { placed, sixteenths in song.setOffset(sixteenths, for: placed.id) },
                               onSetDynamics: { placed, dynamics in song.setDynamics(dynamics, for: placed.id) },
                               onRemove: { placed in song.remove(placed.id) })
                }
                }

                if let mood = song.mood, let anchor = suggestionAnchor,
                   line.chords.contains(where: { $0.id == anchor.id }) {
                    SuggestionStrip(title: "After \(anchor.symbol)", mood: mood,
                                    suggestions: suggestions(after: anchor, mood: mood),
                                    onPick: { pick($0, after: anchor) })
                }
            }

            Button {
                song.lines.append(LyricLine())
            } label: {
                Label("Add instrumental line", systemImage: "plus")
            }
            .buttonStyle(.bordered)
        }
        .coordinateSpace(.named(Self.linesSpace))
    }

    // MARK: - Bars

    private var barsEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Every bar with the strums that will play. Tap a chord to push it ½ beat early (it lands on the “&” before the beat) or put it back on the beat. Pushed chords are outlined; dashed strums are added so you hear the change.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            SongBarsView(song: song,
                         plan: plan,
                         timingChoices: TimingHelper(song: song, plan: plan).choices(for:),
                         onSetOffset: { id, sixteenths in song.setOffset(sixteenths, for: id) })
        }
    }


    // MARK: - Chord ideas

    private var ideasBar: some View {
        HStack(spacing: 12) {
            Toggle(isOn: ideasEnabled) {
                Label("Chord ideas", systemImage: "lightbulb")
            }
            .toggleStyle(.switch)
            .fixedSize()

            if song.mood != nil {
                Picker("Feel", selection: moodBinding) {
                    ForEach(SongMood.allCases) { mood in
                        Label(mood.title, systemImage: mood.symbolName).tag(mood)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .font(.subheadline)
    }

    /// Ideas are on when the song has a feel; off gives you a clean page.
    private var ideasEnabled: Binding<Bool> {
        Binding(get: { song.mood != nil },
                set: { song.mood = $0 ? .happy : nil })
    }

    private var moodBinding: Binding<SongMood> {
        Binding(get: { song.mood ?? .happy }, set: { song.mood = $0 })
    }

    /// The chord the ideas follow: the one you tapped or placed last, else the song's last chord.
    private var suggestionAnchor: PlacedChord? {
        let order = song.playbackOrder
        if let id = selectedChordID, let chosen = order.first(where: { $0.id == id }) { return chosen }
        return order.last
    }

    private func suggestions(after anchor: PlacedChord, mood: SongMood) -> [ChordSuggestion] {
        guard let chord = anchor.chord else { return [] }
        let key = ChordSuggester.key(for: song.chordsForSuggestions)
        return ChordSuggester.suggestions(after: chord, in: key, mood: mood)
    }

    private func pick(_ suggestion: ChordSuggestion, after anchor: PlacedChord) {
        let ids = song.insert(suggestion.symbols, after: anchor.id)
        suggestion.symbols.forEach(addToPalette)
        selectedChordID = ids.last
        if let first = suggestion.chords.first { audio.strum(first, capo: song.capo) }
    }

    // MARK: - Chord bank

    private var isWide: Bool { width >= 760 }

    private var showsBankSidebar: Bool {
        isWide && bankVisible && mode != .lyrics
    }

    private var chordBank: some View {
        SongChordBank(song: song,
                      armedSymbol: $armedSymbol,
                      selectedChord: selectedChordID.flatMap { id in song.playbackOrder.first { $0.id == id } },
                      undoLabel: activeUndo?.label,
                      isUndone: activeUndo?.isUndone ?? false,
                      onTap: { symbol in
                          if mode == .chords { tapPaletteChord(symbol) } else { play(symbol) }
                      },
                      onAudition: { audio.strum($0, capo: song.capo) },
                      onHearInSong: hearInSong,
                      onSwapAll: { from, to in swap(from, to, only: nil) },
                      onSwapOne: { id, to in
                          if let from = song.playbackOrder.first(where: { $0.id == id })?.symbol {
                              swap(from, to, only: [id])
                          }
                      },
                      onTranspose: transpose,
                      onUndo: toggleUndo)
    }

    /// The bank's last change, if the song still looks the way it left it.
    private var activeUndo: BankUndo? {
        guard let undo = bankUndo, song.lines == (undo.isUndone ? undo.before : undo.after) else { return nil }
        return undo
    }

    private func swap(_ from: String, _ to: String, only ids: Set<UUID>?) {
        let before = song.lines
        let changed = withAnimation { song.replaceChord(from, with: to, only: ids) }
        guard changed > 0 else { return }
        addToPalette(to)
        if armedSymbol == from, ids == nil { armedSymbol = to }
        bankUndo = BankUndo(label: "\(from) → \(to)", before: before, after: song.lines)
        showNotice(changed == 1 ? "Swapped in \(to)" : "Swapped \(changed) × \(from) → \(to)")
        play(to)
    }

    private func transpose(_ semitones: Int) {
        audio.stop()
        // Several taps in a row undo as one key change.
        var before = song.lines
        var total = semitones
        if let last = activeUndo, !last.isUndone, let steps = last.steps {
            before = last.before
            total += steps
        }
        withAnimation { song.transposeChords(by: semitones) }
        armedSymbol = nil
        song.usedSymbols.reversed().forEach(addToPalette)
        if total == 0 {
            bankUndo = nil
        } else {
            let label = "key \(total > 0 ? "up" : "down") \(abs(total)) half step\(abs(total) == 1 ? "" : "s")"
            bankUndo = BankUndo(label: label, before: before, after: song.lines, steps: total)
        }
        showNotice("Key of \(ChordSuggester.key(for: song.chordsForSuggestions).name)")
        if let first = song.playbackOrder.first(where: { !$0.isRest }) { play(first.symbol) }
    }

    private func toggleUndo() {
        guard var undo = activeUndo else { return }
        audio.stop()
        withAnimation { song.lines = undo.isUndone ? undo.after : undo.before }
        undo.isUndone.toggle()
        bankUndo = undo
    }

    /// Plays the chord before, the idea, and the chord after (a bar each) at the song's
    /// tempo and strumming, without lighting up the song.
    private func hearInSong(_ original: String, _ replacement: String) {
        let order = song.playbackOrder.filter { !$0.isRest }
        guard !order.isEmpty else { return }
        let index = order.firstIndex { $0.id == selectedChordID && $0.symbol == original }
            ?? order.firstIndex { $0.symbol == original } ?? 0
        var symbols: [String] = []
        if index > 0 { symbols.append(order[index - 1].symbol) }
        symbols.append(replacement)
        if index + 1 < order.count { symbols.append(order[index + 1].symbol) }

        var preview = UserSong()
        preview.lines = [LyricLine(text: "", chords: symbols.map { PlacedChord(symbol: $0, wordIndex: 0, beats: 4) })]
        let start = song.timeline().first { $0.placed.id == order[index].id }?.start ?? 0
        audio.play(chart: preview.chordChart(), capo: song.capo, plan: StrumPlan(plan.pattern(at: start)),
                   bpm: song.tempo, countIn: false)
        audio.isPreview = true
    }

    private func startWith(_ suggestion: ChordSuggestion) {
        guard let line = song.lines.first else { return }
        let ids = song.fill(suggestion.symbols, inLine: line.id)
        suggestion.symbols.forEach(addToPalette)
        selectedChordID = ids.last
        if let first = suggestion.chords.first { audio.strum(first, capo: song.capo) }
    }

    // MARK: - Lines

    private func lineActions(for line: LyricLine) -> LineActions {
        let index = song.lines.firstIndex { $0.id == line.id } ?? 0
        return LineActions(canMoveUp: index > 0,
                           canMoveDown: index < song.lines.count - 1,
                           canDelete: song.lines.count > 1,
                           moveUp: { song.moveLine(line.id, by: -1) },
                           moveDown: { song.moveLine(line.id, by: 1) },
                           insertAbove: { insertLyricLine(at: index) },
                           insertBelow: { insertLyricLine(at: index + 1) },
                           delete: { removeLine(line.id) },
                           copy: { copyLines([line.id]) },
                           duplicate: { duplicateLines([line.id]) },
                           pasteCount: LineClipboard.shared.lines.count,
                           paste: { pasteCopied(at: index + 1) },
                           pasteText: { pasteText(at: index + 1) },
                           select: { withAnimation { selection = [line.id] } },
                           pushChanges: line.chords.isEmpty ? nil : { song.setOffsets(-2, inLine: line.id) },
                           straightenChanges: line.chords.contains { $0.offsetSixteenths != 0 }
                               ? { song.setOffsets(0, inLine: line.id) } : nil,
                           slowsDown: line.chords.isEmpty ? nil : line.ritardando == true,
                           toggleSlowDown: { song.setRitardando(line.ritardando != true, inLine: line.id) },
                           playFromHere: song.playbackOrder.isEmpty ? nil : { play(fromLine: line.id) })
    }

    // MARK: - Copy, paste, select

    private func copyLines(_ ids: Set<UUID>) {
        let lines = song.lines(withIDs: ids)
        guard !lines.isEmpty else { return }
        LineClipboard.shared.copy(lines)
        showNotice("Copied \(lines.count) line\(lines.count == 1 ? "" : "s")")
    }

    private func duplicateLines(_ ids: Set<UUID>) {
        let lines = song.lines(withIDs: ids)
        guard let last = song.lines.lastIndex(where: { ids.contains($0.id) }) else { return }
        withAnimation { _ = song.insertCopies(of: lines, at: last + 1) }
        showNotice("Duplicated \(lines.count) line\(lines.count == 1 ? "" : "s")")
    }

    private func pasteCopied(at index: Int) {
        let lines = LineClipboard.shared.lines
        guard !lines.isEmpty else { return }
        withAnimation { _ = song.insertCopies(of: lines, at: index) }
        showNotice("Pasted \(lines.count) line\(lines.count == 1 ? "" : "s")")
    }

    /// Pastes text from another app (plain lyrics, or a chord sheet with [G]-style chords).
    private func pasteText(at index: Int) {
        guard let text = SystemClipboard.text(), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showNotice("The clipboard doesn’t have any text")
            return
        }
        var sheet = ChordProText.sheet(from: text)
        sheet.renamePatterns(patterns.adopt(sheet.patterns))
        let lines = sheet.lines
        withAnimation { _ = song.insertCopies(of: lines, at: index) }
        lines.flatMap(\.chords).map(\.symbol).forEach(addToPalette)
        let chords = lines.reduce(0) { $0 + $1.chords.count }
        showNotice("Pasted \(lines.count) line\(lines.count == 1 ? "" : "s")" + (chords > 0 ? " with \(chords) chords" : ""))
    }

    private func toggleSelection(_ id: UUID) {
        guard var chosen = selection else { return }
        if chosen.contains(id) { chosen.remove(id) } else { chosen.insert(id) }
        selection = chosen
    }

    private var selectionBar: some View {
        let chosen = selection ?? []
        return HStack(spacing: 6) {
            Text(chosen.isEmpty ? "Tap lines to select them" : "\(chosen.count) selected")
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Spacer(minLength: 4)
            SelectionBarButton(title: "Copy", systemImage: "doc.on.doc") {
                copyLines(chosen)
                withAnimation { selection = nil }
            }
            .disabled(chosen.isEmpty)
            SelectionBarButton(title: "Duplicate", systemImage: "plus.square.on.square") {
                duplicateLines(chosen)
                withAnimation { selection = nil }
            }
            .disabled(chosen.isEmpty)
            SelectionBarButton(title: "Delete", systemImage: "trash", isDestructive: true) {
                withAnimation {
                    song.removeLines(chosen)
                    selection = nil
                }
            }
            .disabled(chosen.isEmpty)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(
            Theme.card
                .shadow(color: Theme.ink.opacity(0.08), radius: 8, y: -2)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func showNotice(_ text: String) {
        noticeTask?.cancel()
        withAnimation(.spring(response: 0.3)) { notice = text }
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { notice = nil }
        }
    }

    // MARK: - Hold and slide

    /// The ≡ handle (hold, then slide to move the line), or a checkbox in Select mode.
    @ViewBuilder
    private func leadingControl(for line: LyricLine) -> some View {
        if let selection {
            let isOn = selection.contains(line.id)
            Button {
                toggleSelection(line.id)
            } label: {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isOn ? Theme.accent : Theme.line)
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isOn ? "Selected" : "Not selected")
        } else {
            let actions = lineActions(for: line)
            Image(systemName: "line.3.horizontal")
                .font(.body.weight(.bold))
                .foregroundStyle(drag?.id == line.id ? Theme.accent : Theme.line)
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
                .gesture(slideGesture(for: line.id))
                .accessibilityLabel("Move line")
                .accessibilityHint("Hold, then slide up or down")
                .accessibilityAction(named: "Move up") { if actions.canMoveUp { actions.moveUp() } }
                .accessibilityAction(named: "Move down") { if actions.canMoveDown { actions.moveDown() } }
        }
    }

    /// Hold for a moment (the line lifts), then slide it to its new place.
    private func slideGesture(for id: UUID) -> some Gesture {
        LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.linesSpace)))
            .onChanged { value in
                guard case .second(true, let movement) = value else { return }
                if drag == nil { beginDrag(id) }
                if let movement { drag?.translation = movement.translation.height }
            }
            .onEnded { _ in endDrag() }
    }

    private func beginDrag(_ id: UUID) {
        guard let index = song.lines.firstIndex(where: { $0.id == id }) else { return }
        focusedLine = nil
        withAnimation(.spring(response: 0.25)) {
            drag = LineDrag(id: id, startIndex: index, frames: lineFrames)
        }
        liftTick += 1
    }

    private func endDrag() {
        guard let current = drag else { return }
        let target = targetIndex(current)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            if target != current.startIndex {
                song.moveLine(from: current.startIndex, to: target)
            }
            drag = nil
        }
    }

    /// Where the held line would land: how many other lines sit above its middle.
    private func targetIndex(_ drag: LineDrag) -> Int {
        guard let frame = drag.frames[drag.id] else { return drag.startIndex }
        let middle = frame.midY + drag.translation
        return song.lines.filter { $0.id != drag.id && (drag.frames[$0.id]?.midY ?? .infinity) < middle }.count
    }

    /// The held line follows your finger; the lines it passes slide out of the way.
    private func rowOffset(_ id: UUID) -> CGFloat {
        guard let drag else { return 0 }
        if id == drag.id { return drag.translation }
        guard let index = song.lines.firstIndex(where: { $0.id == id }),
              let frame = drag.frames[drag.id] else { return 0 }
        let target = targetIndex(drag)
        let gap = frame.height + Self.rowSpacing
        if drag.startIndex < target, index > drag.startIndex, index <= target { return -gap }
        if target < drag.startIndex, index >= target, index < drag.startIndex { return gap }
        return 0
    }

    private func draggableRow<Content: View>(_ id: UUID, @ViewBuilder _ content: () -> Content) -> some View {
        let isHeld = drag?.id == id
        let offset = rowOffset(id)
        return content()
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(Self.linesSpace))
            } action: { frame in
                lineFrames[id] = frame
            }
            .scaleEffect(isHeld ? 1.03 : 1)
            .shadow(color: Theme.ink.opacity(isHeld ? 0.18 : 0), radius: isHeld ? 12 : 0, y: isHeld ? 6 : 0)
            .offset(y: offset)
            .zIndex(isHeld ? 1 : 0)
            .animation(isHeld ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: offset)
    }

    /// Slips in a new line and puts the cursor in it.
    private func insertLyricLine(at index: Int) {
        let id = song.insertLine(at: index)
        mode = .lyrics
        Task {
            // Wait a moment for the lyrics editor to appear before focusing.
            try? await Task.sleep(for: .milliseconds(80))
            focusedLine = id
        }
    }

    private func handleDrop(_ payload: String, lineID: UUID, wordIndex: Int, betweenWords: Bool) -> Bool {
        if payload.hasPrefix("chord:") {
            let symbol = String(payload.dropFirst("chord:".count))
            guard Chord(symbol: symbol) != nil || PlacedChord.isRestSymbol(symbol) else { return false }
            selectedChordID = song.place(symbol, inLine: lineID, atWord: wordIndex, betweenWords: betweenWords)
            addToPalette(symbol)
            play(symbol)
            return true
        }
        if payload.hasPrefix("move:"), let id = UUID(uuidString: String(payload.dropFirst("move:".count))) {
            song.move(id, toLine: lineID, atWord: wordIndex, betweenWords: betweenWords)
            selectedChordID = id
            return true
        }
        if payload.hasPrefix("line:"), let id = UUID(uuidString: String(payload.dropFirst("line:".count))) {
            song.moveLine(id, before: lineID)
            return true
        }
        return false
    }

    private func placeArmed(lineID: UUID, wordIndex: Int, betweenWords: Bool) {
        guard let symbol = armedSymbol else { return }
        selectedChordID = song.place(symbol, inLine: lineID, atWord: wordIndex, betweenWords: betweenWords)
        play(symbol)
    }

    private func tapPaletteChord(_ symbol: String) {
        addToPalette(symbol)
        armedSymbol = (armedSymbol == symbol) ? nil : symbol
        play(symbol)
    }

    private func addToPalette(_ symbol: String) {
        if !palette.contains(symbol) { palette.insert(symbol, at: 0) }
    }

    private func play(_ symbol: String) {
        guard let chord = Chord(symbol: symbol) else { return }
        audio.strum(chord, capo: song.capo)
    }
}

// MARK: - Line controls

/// What you can do to a whole line.
struct LineActions {
    var canMoveUp: Bool
    var canMoveDown: Bool
    var canDelete: Bool
    var moveUp: () -> Void
    var moveDown: () -> Void
    var insertAbove: () -> Void
    var insertBelow: () -> Void
    var delete: () -> Void
    var copy: () -> Void = {}
    var duplicate: () -> Void = {}
    /// How many copied lines are waiting to be pasted.
    var pasteCount = 0
    var paste: () -> Void = {}
    var pasteText: () -> Void = {}
    var select: () -> Void = {}
    /// Push every chord change in the line half a beat early (nil = nothing to push).
    var pushChanges: (() -> Void)? = nil
    /// Put the line's changes back on the beat (nil = none are pushed).
    var straightenChanges: (() -> Void)? = nil
    /// Whether the line slows down (nil = no chords, so nothing to slow).
    var slowsDown: Bool? = nil
    var toggleSlowDown: () -> Void = {}
    /// Start playback here (nil = nothing plays from this line on).
    var playFromHere: (() -> Void)? = nil
}

/// The line being held and slid.
struct LineDrag: Equatable {
    let id: UUID
    let startIndex: Int
    /// Every line's frame when the hold began.
    let frames: [UUID: CGRect]
    var translation: CGFloat = 0
}

/// A small icon-over-title button for the Select bar.
struct SelectionBarButton: View {
    let title: String
    let systemImage: String
    var isDestructive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(isDestructive ? Color.red : Theme.accentDeep)
            .frame(minWidth: 58, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct LineMenu: View {
    let actions: LineActions
    var insertLabel = "Insert lyric line"

    var body: some View {
        Menu {
            if let play = actions.playFromHere {
                Button("Play from this line", systemImage: "play.circle", action: play)
                Divider()
            }
            Button("Move up", systemImage: "arrow.up", action: actions.moveUp)
                .disabled(!actions.canMoveUp)
            Button("Move down", systemImage: "arrow.down", action: actions.moveDown)
                .disabled(!actions.canMoveDown)
            Divider()
            Button("Copy line", systemImage: "doc.on.doc", action: actions.copy)
            Button("Duplicate line", systemImage: "plus.square.on.square", action: actions.duplicate)
            if actions.pasteCount > 0 {
                Button("Paste \(actions.pasteCount) copied line\(actions.pasteCount == 1 ? "" : "s") below",
                       systemImage: "doc.on.clipboard", action: actions.paste)
            }
            Button("Paste text from another app below", systemImage: "text.badge.plus", action: actions.pasteText)
            Button("Select lines…", systemImage: "checkmark.circle", action: actions.select)
            Divider()
            Button("\(insertLabel) above", systemImage: "text.line.first.and.arrowtriangle.forward",
                   action: actions.insertAbove)
            Button("\(insertLabel) below", systemImage: "text.line.last.and.arrowtriangle.forward",
                   action: actions.insertBelow)
            if actions.pushChanges != nil || actions.straightenChanges != nil {
                Divider()
                if let push = actions.pushChanges {
                    Button("Push this line’s chord changes ½ beat early", systemImage: "arrowshape.turn.up.left", action: push)
                }
                if let straighten = actions.straightenChanges {
                    Button("Put this line’s changes on the beat", systemImage: "metronome", action: straighten)
                }
            }
            if let slowsDown = actions.slowsDown {
                Button(slowsDown ? "Keep the tempo steady" : "Slow down across this line (rit.)",
                       systemImage: "tortoise", action: actions.toggleSlowDown)
            }
            Divider()
            Button("Delete line", systemImage: "trash", role: .destructive, action: actions.delete)
                .disabled(!actions.canDelete)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(Theme.accentDeep)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Line options")
    }
}

// MARK: - A line of lyrics with chords above the words

struct LyricChordLine: View {
    let line: LyricLine
    let isArmed: Bool
    /// Each chord's place in playing order, so it can light up while the song plays.
    let playIndices: [UUID: Int]
    let selectedChordID: UUID?
    let actions: LineActions
    /// (payload, word index, between words?) → accepted
    let onDrop: (String, Int, Bool) -> Bool
    let onTapSpot: (Int, Bool) -> Void
    let onPlay: (PlacedChord) -> Void
    let onSetBeats: (PlacedChord, Int) -> Void
    let onSetPattern: (PlacedChord, String?) -> Void
    var timingChoices: (PlacedChord) -> [TimingChoice] = { _ in [] }
    var onSetOffset: (PlacedChord, Int) -> Void = { _, _ in }
    var onSetDynamics: (PlacedChord, Dynamics?) -> Void = { _, _ in }
    let onRemove: (PlacedChord) -> Void

    var body: some View {
        let words = line.words
        HStack(alignment: .top, spacing: 6) {
            FlowLayout(spacing: 0, lineSpacing: 8) {
                // One spot per word, a gap between each pair of words, and a spot at the end of the line.
                ForEach(0...words.count, id: \.self) { index in
                    if index > 0, index < words.count {
                        GapDropTarget(chords: line.chords(at: index, betweenWords: true),
                                      isArmed: isArmed,
                                      chip: chip,
                                      onDrop: { onDrop($0, index, true) },
                                      onTap: { onTapSpot(index, true) })
                    }
                    WordDropTarget(word: index < words.count ? words[index] : nil,
                                   chords: line.chords(at: index, betweenWords: false),
                                   isArmed: isArmed,
                                   chip: chip,
                                   onDrop: { onDrop($0, index, false) },
                                   onTap: { onTapSpot(index, false) })
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if line.ritardando == true {
                Text("rit.")
                    .font(.system(size: 13, weight: .heavy, design: .serif).italic())
                    .foregroundStyle(Theme.accentDeep)
                    .padding(.top, 6)
                    .help("Slows down across this line")
            }
            if let play = actions.playFromHere {
                Button(action: play) {
                    Image(systemName: "play.circle")
                        .font(.title3)
                        .foregroundStyle(Theme.accentDeep)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Play from this line")
                .accessibilityLabel("Play from this line")
            }
            LineMenu(actions: actions)
        }
        .card(padding: 12)
    }

    private func chip(_ placed: PlacedChord) -> PlacedChordChip {
        PlacedChordChip(placed: placed,
                        playIndex: playIndices[placed.id],
                        isSelected: placed.id == selectedChordID,
                        onPlay: { onPlay(placed) },
                        onSetBeats: { onSetBeats(placed, $0) },
                        onSetPattern: { onSetPattern(placed, $0) },
                        timingChoices: { timingChoices(placed) },
                        onSetOffset: { onSetOffset(placed, $0) },
                        onSetDynamics: { onSetDynamics(placed, $0) },
                        onRemove: { onRemove(placed) })
    }
}

struct WordDropTarget: View {
    /// nil = the slot at the end of the line.
    let word: String?
    let chords: [PlacedChord]
    let isArmed: Bool
    let chip: (PlacedChord) -> PlacedChordChip
    let onDrop: (String) -> Bool
    let onTap: () -> Void

    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                ForEach(chords) { placed in chip(placed) }
            }
            .frame(minHeight: 28, alignment: .bottomLeading)

            if let word {
                Text(word)
                    .font(.title3)
                    .foregroundStyle(Theme.ink)
            } else {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.accent.opacity(0.7))
                    .frame(width: 30, height: 24)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Theme.accent.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3])))
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isTargeted ? Theme.accent.opacity(0.25) : (isArmed ? Theme.accent.opacity(0.06) : Color.clear))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .dropDestination(for: String.self) { items, _ in
            guard let payload = items.first else { return false }
            return onDrop(payload)
        } isTargeted: { targeted in
            isTargeted = targeted
        }
    }
}

/// The space between two words: drop or tap a chord here to place it between them.
struct GapDropTarget: View {
    let chords: [PlacedChord]
    let isArmed: Bool
    let chip: (PlacedChord) -> PlacedChordChip
    let onDrop: (String) -> Bool
    let onTap: () -> Void

    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .center, spacing: 2) {
            HStack(spacing: 3) {
                ForEach(chords) { placed in chip(placed) }
            }
            .frame(minHeight: 28, alignment: .bottom)

            // A thin marker where the gap is (shown while placing a chord).
            Capsule()
                .fill(Theme.accent.opacity(isTargeted ? 0.9 : (isArmed || !chords.isEmpty ? 0.45 : 0)))
                .frame(width: 2, height: 20)
                .padding(.vertical, 2)
        }
        .frame(minWidth: isArmed || isTargeted ? 20 : 12)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isTargeted ? Theme.accent.opacity(0.25) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .dropDestination(for: String.self) { items, _ in
            guard let payload = items.first else { return false }
            return onDrop(payload)
        } isTargeted: { targeted in
            isTargeted = targeted
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Space between words")
    }
}

// MARK: - Chord ideas

/// Suggested chords, shown as dashed "ghost" cards. Tap one to add it.
struct SuggestionStrip: View {
    let title: String
    let mood: SongMood
    let suggestions: [ChordSuggestion]
    let onPick: (ChordSuggestion) -> Void

    var body: some View {
        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("\(title) · \(mood.title)", systemImage: mood.symbolName)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accentDeep)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions) { suggestion in
                            Button {
                                onPick(suggestion)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(suggestion.label)
                                        .font(.headline)
                                        .foregroundStyle(Theme.ink)
                                    Text(suggestion.reason)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)
                                }
                                .padding(10)
                                .frame(width: 190, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                                .overlay(RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(Theme.accent.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])))
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityLabel("Add \(suggestion.label). \(suggestion.reason)")
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.accent.opacity(0.08)))
        }
    }
}

struct PlacedChordChip: View {
    let placed: PlacedChord
    /// Its place in playing order (lights up when that chord plays); nil = not played.
    let playIndex: Int?
    var isSelected = false
    let onPlay: () -> Void
    let onSetBeats: (Int) -> Void
    let onSetPattern: (String?) -> Void
    /// Worked out only when the menu opens (it's slow-ish on a long song).
    var timingChoices: () -> [TimingChoice] = { [] }
    var onSetOffset: (Int) -> Void = { _ in }
    var onSetDynamics: (Dynamics?) -> Void = { _ in }
    let onRemove: () -> Void

    @Environment(PatternStore.self) private var patterns
    /// Tapping a chord plays it and shows its shape.
    @State private var showingShape = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            if placed.patternName != nil {
                // The strum changes here.
                Image(systemName: "hand.draw.fill")
                    .font(.caption2.weight(.bold))
                    .help("Strum changes to \(placed.patternName ?? "")")
            }
            if let dynamics = placed.dynamics {
                Text(dynamics.marking)
                    .font(.system(size: 10, weight: .heavy, design: .serif).italic())
                    .help("Volume: \(dynamics.title)")
            }
            if placed.offsetSixteenths != 0 {
                // Comes in early (pushed) or late.
                Image(systemName: placed.offsetSixteenths < 0 ? "arrowshape.turn.up.left.fill" : "arrowshape.turn.up.right.fill")
                    .font(.caption2.weight(.bold))
                    .help(UserSong.timingName(placed.offsetSixteenths))
            }
            if placed.isRest {
                Image(systemName: "pause.fill")
                    .font(.caption2.weight(.bold))
                    .help("A stop: silence")
            }
            Text(placed.symbol)
                .font(.headline)
            if placed.beats != 4 {
                Text("\(placed.beats)")
                    .font(.caption2.weight(.bold))
                    .opacity(0.7)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .modifier(ChipPlayhead(playIndex: playIndex, isSelected: isSelected))
        .onTapGesture {
            onPlay()
            if placed.chord != nil { showingShape = true }
        }
        .popover(isPresented: $showingShape, arrowEdge: .bottom) {
            if let chord = placed.chord {
                ChordShapePopover(symbol: placed.symbol, chord: chord, onPlay: onPlay)
                    .presentationCompactAdaptation(.popover)
            }
        }
        .draggable("move:\(placed.id.uuidString)") {
            ChordChipLabel(symbol: placed.symbol, isArmed: true)
        }
        .contextMenu {
            Menu("Length") {
                ForEach([1, 2, 4, 8], id: \.self) { beats in
                    Button {
                        onSetBeats(beats)
                    } label: {
                        if beats == placed.beats {
                            Label("\(beats) beat\(beats == 1 ? "" : "s")", systemImage: "checkmark")
                        } else {
                            Text("\(beats) beat\(beats == 1 ? "" : "s")")
                        }
                    }
                }
            }
            if let playIndex, playIndex > 0 {        // the first chord can't move
                Menu("Timing", systemImage: "metronome") {
                    TimingMenuItems(choices: timingChoices, current: placed.offsetSixteenths, onPick: onSetOffset)
                }
            }
            Menu("Volume from here", systemImage: "speaker.wave.2") {
                Button {
                    onSetDynamics(nil)
                } label: {
                    if placed.dynamics == nil {
                        Label("Keep the same volume", systemImage: "checkmark")
                    } else {
                        Text("Keep the same volume")
                    }
                }
                Divider()
                ForEach(Dynamics.allCases, id: \.self) { dynamics in
                    Button {
                        onSetDynamics(dynamics)
                    } label: {
                        if placed.dynamics == dynamics {
                            Label(dynamics.title, systemImage: "checkmark")
                        } else {
                            Label(dynamics.title, systemImage: dynamics.symbolName)
                        }
                    }
                }
            }
            Menu("Strum from here", systemImage: "hand.draw") {
                Button {
                    onSetPattern(nil)
                } label: {
                    if placed.patternName == nil {
                        Label("Keep the same strum", systemImage: "checkmark")
                    } else {
                        Text("Keep the same strum")
                    }
                }
                Divider()
                ForEach(patterns.all) { pattern in
                    Button {
                        onSetPattern(pattern.name)
                    } label: {
                        if pattern.name == placed.patternName {
                            Label(pattern.name, systemImage: "checkmark")
                        } else {
                            Text(pattern.name)
                        }
                    }
                }
            }
            Button("Remove", systemImage: "trash", role: .destructive, action: onRemove)
        }
    }
}

// MARK: - Chord palette

struct ChordPalette: View {
    let symbols: [String]
    @Binding var armedSymbol: String?
    @Binding var query: String
    let onTapChord: (String) -> Void
    let onOpenLibrary: () -> Void

    private var shown: [String] {
        query.isEmpty ? symbols : ChordLibrary.search(query).prefix(30).map(\.guitarSymbol)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Find any chord (Cadd9, F#m7, B flat…)", text: $query)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            if let first = shown.first { onTapChord(first) }
                        }
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(Theme.background))

                Button(action: onOpenLibrary) {
                    Label("Library", systemImage: "square.grid.3x3")
                }
                .buttonStyle(.bordered)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(shown, id: \.self) { symbol in
                        ChordChipLabel(symbol: symbol, isArmed: armedSymbol == symbol)
                            .onTapGesture { onTapChord(symbol) }
                            .draggable("chord:\(symbol)") {
                                ChordChipLabel(symbol: symbol, isArmed: true)
                            }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding()
        .background(
            Theme.card
                .shadow(color: Theme.ink.opacity(0.08), radius: 8, y: -2)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

#Preview {
    NavigationStack {
        SongBuilderView(song: UserSong(title: "Preview Song",
                                       lines: [LyricLine(text: "Strumming on a summer night",
                                                         chords: [PlacedChord(symbol: "G", wordIndex: 0),
                                                                  PlacedChord(symbol: "Em", wordIndex: 3)])]))
    }
    .environment(PatternStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("preview-patterns.json")))
    .environment(GuitarAudioEngine())
    .environment(SongStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("preview-songs.json")))
}

// MARK: - Following the playhead cheaply

/// Lights up a chord chip while its chord plays. Only this modifier watches the
/// playhead, so the chip itself (and its menus) isn't rebuilt on every strum.
struct ChipPlayhead: ViewModifier {
    let playIndex: Int?
    let isSelected: Bool
    @Environment(GuitarAudioEngine.self) private var audio

    func body(content: Content) -> some View {
        let isActive = playIndex != nil && !audio.isPreview && audio.currentEvent?.entryID == playIndex
        content
            .background(Capsule().fill(isActive ? Theme.accent : Theme.accent.opacity(0.16)))
            .overlay(Capsule().strokeBorder(Theme.accentDeep, lineWidth: isSelected && !isActive ? 2 : 0))
            .foregroundStyle(isActive ? Color.white : Theme.accentDeep)
            .scaleEffect(isActive ? 1.1 : 1)
            .animation(.easeOut(duration: 0.1), value: isActive)
    }
}

/// The strum pattern card's live part: the pattern in use and the step being played.
struct LivePatternStrip: View {
    let plan: StrumPlan
    let mainPattern: StrumPattern
    @Environment(GuitarAudioEngine.self) private var audio

    var body: some View {
        let event = audio.isPlaying ? audio.currentEvent : nil
        StrumPatternView(pattern: event.map { plan.pattern(at: $0.quarter) } ?? mainPattern,
                         activeSlot: event?.slot)
        if audio.isCountingIn {
            Text("Get ready…")
                .font(.headline)
                .foregroundStyle(Theme.accent)
        }
    }
}

/// Works out a chord's Timing menu (only when the menu is opened).
struct TimingHelper {
    let song: UserSong
    let plan: StrumPlan

    /// The choices for one chord (the first chord of the song has none). Quarter-beat
    /// moves only show where the strumming is in 16th notes.
    func choices(for placed: PlacedChord) -> [TimingChoice] {
        let timeline = song.timeline()
        guard let slot = timeline.first(where: { $0.placed.id == placed.id }), slot.index > 0 else { return [] }
        let sixteenths = plan.pattern(at: slot.nominalStart).stepsPerQuarter >= 4
        return UserSong.timingChoices
            .filter { !$0.needsSixteenths || sixteenths || $0.offset == placed.offsetSixteenths }
            .map { choice in
                var choice = choice
                choice.isEnabled = song.canSetOffset(choice.offset, for: placed.id)
                return choice
            }
    }
}

/// A chord-bank change that can be undone and redone (to compare before and after).
struct BankUndo {
    var label: String
    var before: [LyricLine]
    var after: [LyricLine]
    /// For key changes: how many half steps in all.
    var steps: Int? = nil
    var isUndone = false
}

/// The shape of a chord in the lyrics, shown when you tap it.
struct ChordShapePopover: View {
    let symbol: String
    let chord: Chord
    let onPlay: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text(symbol)
                .font(.title2.bold())
                .foregroundStyle(Theme.ink)
            Text(chord.spokenName)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let voicing = GuitarVoicings.voicing(for: chord) {
                FretboardDiagram(voicing: voicing)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 120, height: 150)
                    .accessibilityLabel("\(symbol) chord shape")
            } else {
                Text("No shape for this one yet")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(width: 140, height: 80)
            }
            Button("Hear it", systemImage: "speaker.wave.2.fill", action: onPlay)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(16)
        .frame(minWidth: 170)
    }
}
