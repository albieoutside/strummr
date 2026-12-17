//
//  SongListView.swift
//  Strummr
//
//  Your written songs.
//

import SwiftUI

struct SongListView: View {
    @Environment(SongStore.self) private var store
    var onOpen: (UUID) -> Void

    var body: some View {
        Group {
            if store.songs.isEmpty {
                ContentUnavailableView {
                    Label("No songs yet", systemImage: "music.note.list")
                } description: {
                    Text("Write some lyrics, then drag chords onto the words.")
                } actions: {
                    Button("Write a Song") { createSong() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    ForEach(store.songs) { song in
                        Button {
                            onOpen(song.id)
                        } label: {
                            SongRow(song: song)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Theme.card)
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                store.delete(song.id)
                            }
                        }
                    }
                    .onDelete { store.delete(at: $0) }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .tanBackground()
        .navigationTitle("My Songs")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Song", systemImage: "plus") { createSong() }
            }
        }
    }

    private func createSong() {
        let song = store.newSong()
        onOpen(song.id)
    }
}

private struct SongRow: View {
    let song: UserSong

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.title3)
                .foregroundStyle(Theme.accent)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Theme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                Text(song.usedSymbols.isEmpty ? "No chords yet" : song.usedSymbols.prefix(6).joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(Theme.accentDeep)
                    .lineLimit(1)
            }
            Spacer()
            Text(song.updatedAt, format: .dateTime.month(.abbreviated).day())
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
