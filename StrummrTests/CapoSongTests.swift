//
//  CapoSongTests.swift
//  StrummrTests
//
//  A capo on your own songs: saved with the song, read from chord sheets, and used
//  when the song plays.
//

import Foundation
import Testing
@testable import Strummr

struct CapoSongTests {
    @Test func capoIsSavedAndOlderSongsHaveNone() throws {
        var song = UserSong()
        #expect(song.capo == 0)
        song.capo = 3
        let saved = try JSONDecoder().decode(UserSong.self, from: try JSONEncoder().encode(song))
        #expect(saved.capo == 3)
        song.capo = 0
        #expect(song.capoFret == nil)

        // A song saved before capos existed.
        var old = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(UserSong())) as! [String: Any]
        old.removeValue(forKey: "capoFret")
        let loaded = try JSONDecoder().decode(UserSong.self, from: try JSONSerialization.data(withJSONObject: old))
        #expect(loaded.capo == 0)
    }

    @Test func sheetsCanSetTheCapo() {
        #expect(ChordProText.sheet(from: "{capo: 2}\n[G]Hello [C]there").capo == 2)
        #expect(ChordProText.sheet(from: "Capo: 4th fret\nG   C\nHello there").capo == 4)
        #expect(ChordProText.sheet(from: "[G]Hello").capo == nil)
    }

    @Test func capoRaisesThePitch() throws {
        var song = UserSong()
        song.lines = [LyricLine(text: "one", chords: [PlacedChord(symbol: "G", wordIndex: 0)])]
        let g = try #require(Chord(symbol: "G"))
        let open = SongRenderer.playbackNotes(for: g, capo: 0)
        let capo2 = SongRenderer.playbackNotes(for: g, capo: 2)
        #expect(capo2 == open.map { $0 + 2 })

        song.capo = 2
        #expect(PlayAlongSheet(song: song, plan: StrumPlan(.oldFaithful)).capo == 2)
    }
}
