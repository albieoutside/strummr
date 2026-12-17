//
//  ChordLibraryView.swift
//  Strummr
//
//  Every chord with a diagram. Search by name ("Am7", "C sus", "B flat minor"),
//  filter by root or chord type, tap to hear it, and drag it into a song.
//

import SwiftUI

struct ChordLibraryView: View {
    /// When set, the library acts as a picker for the song builder.
    var onPick: ((Chord) -> Void)? = nil

    @State private var query = ""
    @State private var family: ChordFamily?
    @State private var root: PitchClass?
    @State private var lastTapped: Chord?
    @Environment(GuitarAudioEngine.self) private var audio   // shared with the whole app (see ContentView)

    private var results: [Chord] {
        ChordLibrary.search(query, family: family, root: root)
    }

    var body: some View {
        let results = self.results
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                filterRow {
                    FilterChip(title: "All keys", isSelected: root == nil) { root = nil }
                    ForEach(ChordLibrary.roots, id: \.self) { pitch in
                        FilterChip(title: pitch.guitarName, isSelected: root == pitch) {
                            root = (root == pitch) ? nil : pitch
                        }
                    }
                }
                filterRow {
                    FilterChip(title: "All types", isSelected: family == nil) { family = nil }
                    ForEach(ChordFamily.allCases) { kind in
                        FilterChip(title: kind.label, isSelected: family == kind) {
                            family = (family == kind) ? nil : kind
                        }
                    }
                }

                Text(onPick == nil
                     ? "\(results.count) chords · tap to hear"
                     : "\(results.count) chords · tap to add to your song")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 12)], spacing: 12) {
                        ForEach(results, id: \.self) { chord in
                            ChordDiagramView(name: chord.guitarSymbol,
                                             chord: chord,
                                             highlighted: chord == lastTapped,
                                             caption: chord.quality.displayName)
                                .onTapGesture { tap(chord) }
                                .draggable("chord:\(chord.guitarSymbol)") {
                                    ChordChipLabel(symbol: chord.guitarSymbol, isArmed: true)
                                }
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 1000)
            .frame(maxWidth: .infinity)
        }
        .tanBackground()
        .navigationTitle("Chord Library")
        .searchable(text: $query, prompt: "Search chords, e.g. Am7 or C sus")
        .onDisappear { audio.stop() }
    }

    private func filterRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) { content() }
                .padding(.vertical, 2)
        }
    }

    private func tap(_ chord: Chord) {
        lastTapped = chord
        audio.strum(chord, capo: 0)
        onPick?(chord)
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(isSelected ? Theme.accent : Theme.card))
                .overlay(Capsule().strokeBorder(isSelected ? Color.clear : Theme.line))
                .foregroundStyle(isSelected ? Color.white : Theme.ink)
        }
        .buttonStyle(PressableStyle())
    }
}

/// The little rounded chord label used in the palette and while dragging.
struct ChordChipLabel: View {
    let symbol: String
    var isArmed = false

    var body: some View {
        Text(symbol)
            .font(.headline)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(isArmed ? Theme.accent : Theme.card))
            .overlay(Capsule().strokeBorder(isArmed ? Color.clear : Theme.line))
            .foregroundStyle(isArmed ? Color.white : Theme.ink)
    }
}

#Preview {
    NavigationStack { ChordLibraryView() }
        .environment(GuitarAudioEngine())
}
