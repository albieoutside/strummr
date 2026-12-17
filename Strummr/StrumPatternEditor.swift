//
//  StrumPatternEditor.swift
//  Strummr
//
//  Make your own strumming pattern: tap each step to cycle
//  ↓ down → ↑ up → ghost (a light brush) → ✕ mute → • rest, choose 8th or 16th notes and how many
//  counts it lasts (4 to 8), hear it on a few chords, and save it. Switch to Fingerpick
//  to pick single strings instead: bass → other bass → string 3 → 2 → 1 → pinch → rest.
//
//  Also here: `PatternMenu`, the pattern picker used by the song screens.
//

import SwiftUI

struct StrumPatternEditor: View {
    var onSave: (StrumPattern) -> Void
    var onDelete: ((StrumPattern) -> Void)? = nil

    @Environment(PatternStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: StrumPattern
    @State private var tempo: Double = 90
    @State private var audio = GuitarAudioEngine()
    @State private var confirmingDelete = false
    /// Tapping a step cycles through picked strings instead of strums.
    @State private var picking: Bool
    private let isExisting: Bool

    /// - Parameter pattern: a custom pattern to edit, or a preset/nil to start a new one from.
    init(pattern: StrumPattern?,
         onSave: @escaping (StrumPattern) -> Void,
         onDelete: ((StrumPattern) -> Void)? = nil) {
        self.onSave = onSave
        self.onDelete = onDelete
        if let pattern, !pattern.isBuiltIn {
            _draft = State(initialValue: pattern)
            isExisting = true
        } else {
            let start = pattern ?? .oldFaithful
            _draft = State(initialValue: StrumPattern(name: "My Pattern",
                                                      steps: start.steps,
                                                      stepsPerQuarter: start.stepsPerQuarter))
            isExisting = false
        }
        _picking = State(initialValue: pattern?.isFingerpicking ?? false)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    TextField("Pattern name", text: $draft.name)
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .textFieldStyle(.plain)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line.opacity(0.7)))

                    Picker("Style", selection: style) {
                        Label("Strum", systemImage: "hand.draw").tag(false)
                        Label("Fingerpick", systemImage: "hand.point.up.left").tag(true)
                    }
                    .pickerStyle(.segmented)

                    Picker("Feel", selection: subdivision) {
                        Text("8th notes").tag(2)
                        Text("16th notes").tag(4)
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Counts")
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(Theme.ink.opacity(0.7))
                        Picker("Counts", selection: beatCount) {
                            ForEach(Array(StrumPattern.beatRange), id: \.self) { count in
                                Text("\(count)").tag(count)
                            }
                        }
                        .pickerStyle(.segmented)
                        Text(draft.beats > 4
                             ? "Counts 1 to \(draft.beats), then it repeats. Longer than a bar of 4, so it carries on across bars."
                             : "Counts 1 to 4, then it repeats every bar.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    stepGrid

                    legend

                    previewCard

                    if isExisting, onDelete != nil {
                        Button("Delete pattern", systemImage: "trash", role: .destructive) {
                            confirmingDelete = true
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .tanBackground()
            .navigationTitle(isExisting ? "Edit Pattern" : "New Pattern")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        audio.stop()
                        onSave(store.save(draft))
                        dismiss()
                    }
                    .disabled(draft.steps.allSatisfy { $0 == nil })
                }
            }
            .confirmationDialog("Delete “\(draft.name)”?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.delete(draft)
                    onDelete?(draft)
                    dismiss()
                }
            }
            .task {
                while !Task.isCancelled {
                    audio.tick()
                    try? await Task.sleep(for: .milliseconds(30))
                }
            }
            .onChange(of: draft.steps) {
                // Hear edits right away while previewing.
                if audio.isPlaying {
                    audio.stop()
                    togglePreview()
                }
            }
            .onAppear {
                audio.warmUp(chords: ["G", "C", "D"].compactMap { Chord(symbol: $0) }, capo: 0)
            }
            .onDisappear { audio.stop() }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 620)
        #endif
    }

    // MARK: - Steps

    /// One row per beat: 2 steps (8ths) or 4 steps (16ths).
    private var stepGrid: some View {
        let counts = draft.counts
        let perBeat = max(1, draft.stepsPerQuarter)
        return VStack(spacing: 10) {
            ForEach(0..<draft.beats, id: \.self) { beat in
                HStack(spacing: 10) {
                    ForEach(0..<perBeat, id: \.self) { sub in
                        let index = beat * perBeat + sub
                        if draft.steps.indices.contains(index) {
                            EditableStep(step: draft.steps[index],
                                         count: counts[index],
                                         isBeat: sub == 0,
                                         isActive: isPlayingStep(index)) {
                                draft.steps[index] = Self.next(after: draft.steps[index], picking: picking)
                            }
                        }
                    }
                }
            }
        }
        .card(padding: 14)
    }

    private func isPlayingStep(_ index: Int) -> Bool {
        guard audio.isPlaying, let slot = audio.currentEvent?.slot, !draft.steps.isEmpty else { return false }
        return slot % draft.steps.count == index
    }

    /// Strum: ↓ → ↑ → ghost (light ↓) → ✕ → • → ↓
    /// Fingerpick: bass → other bass → string 3 → 2 → 1 → pinch → • → bass
    static func next(after step: StrumDirection?, picking: Bool = false) -> StrumDirection? {
        let cycle: [StrumDirection] = picking ? StrumDirection.picks : StrumDirection.strums
        // A rest, or a step from the other style, starts the cycle.
        guard let step, let index = cycle.firstIndex(of: step) else { return cycle[0] }
        return index + 1 < cycle.count ? cycle[index + 1] : nil
    }

    /// Switching style swaps in a starting pattern of that kind (same length and feel)
    /// if the pattern has none of its steps yet.
    private var style: Binding<Bool> {
        Binding(get: { picking },
                set: { newValue in
                    picking = newValue
                    audio.stop()
                    if newValue, !draft.isFingerpicking {
                        let start = StrumPattern.simplePicking
                            .resampled(toStepsPerQuarter: draft.stepsPerQuarter)
                            .withBeats(draft.beats)
                        draft.steps = start.steps
                    } else if !newValue, draft.isFingerpicking {
                        draft.steps = draft.steps.map { step in
                            guard let step else { return nil }
                            return step.isPick ? .down : step
                        }
                    }
                })
    }

    private var beatCount: Binding<Int> {
        Binding(get: { draft.beats },
                set: { newValue in draft = draft.withBeats(newValue) })
    }

    private var subdivision: Binding<Int> {
        Binding(get: { draft.stepsPerQuarter },
                set: { newValue in
                    audio.stop()
                    draft = draft.resampled(toStepsPerQuarter: newValue)
                })
    }

    private var legend: some View {
        FlowLayout(spacing: 14, lineSpacing: 8) {
            ForEach(picking ? StrumDirection.picks : StrumDirection.strums, id: \.self) { direction in
                Label(direction.label, systemImage: direction.symbolName)
                    .foregroundStyle(StepBubble.color(for: direction))
            }
            Label("Rest", systemImage: "circle.fill")
                .foregroundStyle(.secondary)
                .imageScale(.small)
        }
        .font(.system(.footnote, design: .rounded, weight: .semibold))
    }

    // MARK: - Preview

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Button {
                    togglePreview()
                } label: {
                    Label(audio.isPlaying ? "Stop" : "Preview", systemImage: audio.isPlaying ? "stop.fill" : "play.fill")
                        .frame(minWidth: 90)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Text("G → C → D → G")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Image(systemName: "tortoise").foregroundStyle(.secondary)
                Slider(value: $tempo, in: 50...160, step: 1)
                Image(systemName: "hare").foregroundStyle(.secondary)
                Text("\(Int(tempo)) BPM")
                    .monospacedDigit()
                    .frame(width: 72, alignment: .trailing)
            }
        }
        .card()
    }

    private func togglePreview() {
        if audio.isPlaying {
            audio.stop()
            return
        }
        var song = UserSong(title: draft.name)
        song.lines = [LyricLine(text: "", chords: ["G", "C", "D", "G"].map { PlacedChord(symbol: $0, wordIndex: 0) })]
        audio.play(chart: song.chordChart(), capo: 0, pattern: draft, bpm: tempo, countIn: false)
    }
}

/// A big tappable step for the editor.
struct EditableStep: View {
    let step: StrumDirection?
    let count: String
    let isBeat: Bool
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(isActive ? Theme.accent : Theme.background)
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(step == nil ? Theme.line : StepBubble.color(for: step!).opacity(0.5), lineWidth: 2)
                    if let step {
                        Image(systemName: step.symbolName)
                            .font(.system(size: 24, weight: .heavy))
                            .foregroundStyle(isActive ? Color.white : StepBubble.color(for: step))
                    } else {
                        Circle().fill(Color.secondary).frame(width: 7, height: 7)
                    }
                }
                .frame(height: 58)
                Text(count)
                    .font(.system(size: 13, weight: isBeat ? .heavy : .medium, design: .rounded))
                    .foregroundStyle(isBeat ? Theme.ink : Theme.ink.opacity(0.5))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Beat \(count): \(step?.label ?? "Rest"). Tap to change.")
    }
}

// MARK: - Pattern picker

/// The pattern menu: built-in patterns, your patterns, and "New pattern…".
struct PatternMenu: View {
    @Binding var selection: StrumPattern
    @Environment(PatternStore.self) private var store
    @State private var editing: EditRequest?

    private struct EditRequest: Identifiable {
        let id = UUID()
        let pattern: StrumPattern?
    }

    var body: some View {
        Menu {
            Section("Strumming") {
                ForEach(StrumPattern.presets.filter { !$0.isFingerpicking }) { pattern in choice(pattern) }
            }
            Section("Fingerpicking") {
                ForEach(StrumPattern.presets.filter(\.isFingerpicking)) { pattern in choice(pattern) }
            }
            if !store.custom.isEmpty {
                Section("Your patterns") {
                    ForEach(store.custom) { pattern in choice(pattern) }
                }
            }
            Divider()
            Button("New pattern…", systemImage: "plus") {
                editing = EditRequest(pattern: selection)
            }
            if !selection.isBuiltIn {
                Button("Edit “\(selection.name)”…", systemImage: "pencil") {
                    editing = EditRequest(pattern: selection)
                }
            }
        } label: {
            Label(selection.name, systemImage: "hand.draw")
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
        }
        .fixedSize()
        .sheet(item: $editing) { request in
            StrumPatternEditor(pattern: request.pattern,
                               onSave: { saved in selection = saved },
                               onDelete: { deleted in
                                   if deleted.id == selection.id { selection = .oldFaithful }
                               })
            .environment(store)
        }
    }

    private func choice(_ pattern: StrumPattern) -> some View {
        Button {
            selection = pattern
        } label: {
            if pattern.id == selection.id {
                Label(pattern.name, systemImage: "checkmark")
            } else {
                Text(pattern.name)
            }
        }
    }
}

#Preview {
    StrumPatternEditor(pattern: nil, onSave: { _ in })
        .environment(PatternStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("preview-patterns.json")))
}
