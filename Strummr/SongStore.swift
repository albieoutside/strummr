//
//  SongStore.swift
//  Strummr
//
//  Keeps your written songs and saves them to a JSON file
//  (Application Support/Strummr/songs.json) after every change.
//

import Foundation
import Observation

@MainActor
@Observable
final class SongStore {
    private(set) var songs: [UserSong] = []

    @ObservationIgnored private let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
        load()
    }

    static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Strummr", isDirectory: true)
            .appendingPathComponent("songs.json")
    }

    func song(id: UUID) -> UserSong? {
        songs.first { $0.id == id }
    }

    @discardableResult
    func newSong() -> UserSong {
        var song = UserSong()
        song.title = songs.isEmpty ? "My First Song" : "Untitled Song"
        songs.insert(song, at: 0)
        save()
        return song
    }

    /// Adds a finished song (e.g. one copied from a chart) at the top of the list.
    func add(_ song: UserSong) {
        songs.insert(song, at: 0)
        save()
    }

    func update(_ song: UserSong) {
        guard let index = songs.firstIndex(where: { $0.id == song.id }) else { return }
        var updated = song
        updated.updatedAt = Date()
        songs[index] = updated
        save()
    }

    func delete(_ id: UUID) {
        songs.removeAll { $0.id == id }
        save()
    }

    func delete(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where songs.indices.contains(index) {
            songs.remove(at: index)
        }
        save()
    }

    // MARK: - Files

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([UserSong].self, from: data) else { return }
        songs = decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(songs)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Strummr: couldn’t save songs: \(error)")
        }
    }
}
