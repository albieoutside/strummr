//
//  SongChordBank.swift
//  Strummr
//
//  The chord bank: every chord the song uses, on the side while you write (in a
//  panel you can pull up on iPhone). Each chord shows its shape, its role in the key
//  (I, IV, vi…) and how often it's played. Tap one to hear it and get it ready to
//  place, or drag it onto a word.
//
//  It's also the place to experiment: "Try" a chord to get other colors of it
//  (C → Cadd9, Cmaj7, Csus2…), its relative minor or major, or a smoother bass.
//  Tap an idea to hear it on its own, "Hear it in the song" to hear it between the
//  chords around it, then swap it in everywhere (or just where you tapped). Every
//  swap can be undone and redone, so you can flip between the two and compare. You
//  can also move the whole song up or down a half step to try another key.
//

import SwiftUI

struct SongChordBank: View {
    let song: UserSong
    @Binding var armedSymbol: String?
    /// The chord last tapped in the lyrics, for "Just the one I tapped".
    let selectedChord: PlacedChord?
    /// The last swap or key change, if it can still be undone (or redone).
    let undoLabel: String?
    let isUndone: Bool
    /// Hear the chord and get it ready to place.
    let onTap: (String) -> Void
    let onAudition: (Chord) -> Void
    /// Play the chords around it with the idea in its place.
    let onHearInSong: (_ original: String, _ replacement: String) -> Void
    let onSwapAll: (_ original: String, _ replacement: String) -> Void
    let onSwapOne: (_ id: UUID, _ replacement: String) -> Void
    let onTranspose: (Int) -> Void
    let onUndo: () -> Void

    /// The chord whose ideas are showing.
    @State private var open: String?
    /// The idea being tried for each chord.
    @State private var trying: [String: String] = [:]

    private var symbols: [String] {
        song.usedSymbols.filter { !PlacedChord.isRestSymbol($0) }
    }

    var body: some View {
        let counts = song.chordCounts
        let key = ChordSuggester.key(for: song.chordsForSuggestions)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                header(key: key)

                if symbols.isEmpty {
                    Text("Chords you place show up here, so you can reuse them, hear them and try other chords in their place.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(symbols, id: \.self) { symbol in
                    card(symbol, count: counts[symbol] ?? 0, key: key)
                }
            }
            .padding()
        }
    }

    // MARK: - Header

    private func header(key: MusicalKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Song chords", systemImage: "rectangle.stack")
                .font(.headline)
                .foregroundStyle(Theme.ink)

            if !symbols.isEmpty {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Key of \(key.name)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if song.capo > 0 {
                            // The shapes are in one key; with the capo it sounds in another.
                            Text("Sounds in \(MusicalKey(tonic: key.tonic.transposed(by: song.capo), isMinor: key.isMinor).name) with capo \(song.capo)")
                                .font(.caption)
                                .foregroundStyle(Theme.accentDeep)
                        }
                    }
                    Spacer(minLength: 0)
                    Button { onTranspose(-1) } label: { Image(systemName: "minus") }
                        .help("Move the whole song down a half step")
                        .accessibilityLabel("Whole song down a half step")
                    Button { onTranspose(1) } label: { Image(systemName: "plus") }
                        .help("Move the whole song up a half step")
                        .accessibilityLabel("Whole song up a half step")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let undoLabel {
                Button(isUndone ? "Redo: \(undoLabel)" : "Undo: \(undoLabel)",
                       systemImage: isUndone ? "arrow.uturn.forward" : "arrow.uturn.backward",
                       action: onUndo)
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.bordered)
                    .tint(Theme.accentDeep)
            }
        }
    }

    // MARK: - A chord

    private func card(_ symbol: String, count: Int, key: MusicalKey) -> some View {
        let chord = Chord(symbol: symbol)
        let isArmed = armedSymbol == symbol
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if let chord, let voicing = GuitarVoicings.voicing(for: chord) {
                    FretboardDiagram(voicing: voicing)
                        .foregroundStyle(Theme.ink)
                        .frame(width: 48, height: 60)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(symbol)
                        .font(.title3.bold())
                        .foregroundStyle(isArmed ? Theme.accentDeep : Theme.ink)
                    HStack(spacing: 6) {
                        if let chord, let numeral = ChordSuggester.numeral(for: chord, in: key) {
                            Text(numeral)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.accentDeep)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Theme.accent.opacity(0.15)))
                        }
                        Text("×\(count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Button {
                    withAnimation(.snappy) { open = open == symbol ? nil : symbol }
                } label: {
                    Image(systemName: open == symbol ? "chevron.up" : "wand.and.stars")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.bordered)
                .help("Try other chords in its place")
                .accessibilityLabel(open == symbol ? "Hide ideas for \(symbol)" : "Try other chords instead of \(symbol)")
            }
            .contentShape(Rectangle())
            .onTapGesture { onTap(symbol) }
            .draggable("chord:\(symbol)") {
                ChordChipLabel(symbol: symbol, isArmed: true)
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Plays it and gets it ready to place: then tap a word.")

            if open == symbol, let chord {
                ideas(for: symbol, chord: chord, count: count)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(isArmed ? Theme.accent.opacity(0.14) : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .strokeBorder(isArmed ? Theme.accent : Theme.line.opacity(0.7), lineWidth: isArmed ? 2 : 1))
    }

    // MARK: - Trying other chords

    private func ideas(for symbol: String, chord: Chord, count: Int) -> some View {
        let ideas = ChordVariations.ideas(for: chord)
        let picked = trying[symbol].flatMap { pick in ideas.first { $0.symbol == pick } }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Try instead: tap one to hear it")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(ideas) { idea in
                    let isPicked = idea.symbol == picked?.symbol
                    Button {
                        trying[symbol] = idea.symbol
                        onAudition(idea.chord)
                    } label: {
                        Text(idea.symbol)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(isPicked ? Theme.accent : Theme.background))
                            .foregroundStyle(isPicked ? Color.white : Theme.ink)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint(idea.reason)
                }
            }

            if let picked {
                Text("**\(symbol) → \(picked.symbol)**: \(picked.reason.lowercased())")
                    .font(.footnote)
                    .foregroundStyle(Theme.ink)

                FlowLayout(spacing: 8, lineSpacing: 8) {
                    Button("Hear it in the song", systemImage: "play.circle") {
                        onHearInSong(symbol, picked.symbol)
                    }
                    .buttonStyle(.bordered)

                    Button(count == 1 ? "Swap it in" : "Swap all \(count)", systemImage: "arrow.2.squarepath") {
                        onSwapAll(symbol, picked.symbol)
                        trying[symbol] = nil
                        withAnimation(.snappy) { open = picked.symbol }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)

                    if let selectedChord, selectedChord.symbol == symbol, count > 1 {
                        Button("Just the one I tapped", systemImage: "hand.tap") {
                            onSwapOne(selectedChord.id, picked.symbol)
                            trying[symbol] = nil
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .font(.footnote.weight(.semibold))
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.accent.opacity(0.07)))
    }
}
