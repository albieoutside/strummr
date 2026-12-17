//
//  AudioSession.swift
//  Strummr
//
//  One audio setup for the whole app (iPhone/iPad).
//
//  The tuner needs the microphone, and switching the audio session between
//  "play" and "play and record" while sound is playing stops every audio engine
//  for a moment — that's what made the home-screen string go silent when you
//  tapped Tuner. So the session is set to play-and-record once, before anything
//  plays, and never switched again. The microphone itself only turns on when you
//  press Tune my guitar.
//

import AVFoundation

@MainActor
enum AudioSession {
    private static var isConfigured = false

    /// Call before starting any audio engine (input or output). Cheap after the first call.
    static func activate() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        if !isConfigured {
            // .default mode keeps playback at full volume (.measurement turns it way down).
            // .defaultToSpeaker plays out loud instead of through the earpiece.
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .allowBluetoothA2DP, .allowAirPlay])
            isConfigured = true
        }
        try session.setActive(true)
        #endif
    }
}
