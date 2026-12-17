//
//  GuitarAudioEngine.swift
//  Strummr
//
//  Plays rendered audio through AVAudioEngine and tracks where playback is,
//  so the UI can highlight the current bar and strum arrow.
//
//  Pressing Play doesn't wait for the whole song: the strums are worked out and
//  the first couple of seconds mixed in the background, playback starts, and the
//  rest is mixed while it plays. Notes a song uses can be rendered ahead of time
//  with `warmUp`, so even the first press starts right away.
//

import AVFoundation
import Observation

@MainActor
@Observable
final class GuitarAudioEngine {
    private(set) var isPlaying = false
    /// Play was pressed and the first bit of audio is being mixed (a fraction of a second).
    private(set) var isPreparing = false
    private(set) var isCountingIn = false
    /// A short audition (like the chord bank's "Hear it in the song"), not the song itself:
    /// the song's chords and bars don't light up for it. Cleared by `stop()`.
    var isPreview = false
    /// The chord entry sounding now (changes once per chord, not on every strum), for
    /// screens that only care which chord is playing.
    private(set) var currentEntryID: Int?
    /// The eighth note being played right now (nil when stopped or counting in).
    private(set) var currentEvent: StrumEvent?
    private(set) var lastError: String?

    private let engine = AVAudioEngine()
    private let songPlayer = AVAudioPlayerNode()
    private let previewPlayer = AVAudioPlayerNode()
    /// One player per guitar string, so strummed strings ring together
    /// and re-plucking a string cuts off only that string (like a real guitar).
    private let stringPlayers = (0..<6).map { _ in AVAudioPlayerNode() }
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    /// Everything the guitar plays goes through: mixer → acoustic body EQ → small room.
    private let instrumentBus = AVAudioMixerNode()
    private let bodyEQ = AVAudioUnitEQ(numberOfBands: 4)
    private let room = AVAudioUnitReverb()
    private let stereo = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    private let bank = PluckBank(sampleRate: 44_100)
    private let renderer = SongRenderer(sampleRate: 44_100)

    /// What's playing: its strums, count-in and length.
    private struct Playback {
        var events: [StrumEvent]
        var countInDuration: Double
        var duration: Double

        /// The last strum at or before this time (binary search: events are in time order).
        func event(at seconds: Double) -> StrumEvent? {
            var low = 0
            var high = events.count
            while low < high {
                let mid = (low + high) / 2
                if events[mid].time <= seconds { low = mid + 1 } else { high = mid }
            }
            return low > 0 ? events[low - 1] : nil
        }
    }

    @ObservationIgnored private var timeline: Playback?
    @ObservationIgnored private var isSetUp = false
    /// Changes on every play/stop, so audio from an old press is never scheduled.
    @ObservationIgnored private var playToken = 0

    // MARK: - Controls

    /// Strum a single chord shape (when you tap a chord).
    func strum(_ shape: Chord, capo: Int, direction: StrumDirection = .down) {
        guard startEngine() else { return }
        let samples = renderer.renderStrum(shape: shape, capo: capo, direction: direction, bank: bank)
        guard let buffer = makeBuffer(samples) else { return }
        previewPlayer.stop()
        previewPlayer.scheduleBuffer(buffer, at: nil, options: .interrupts)
        previewPlayer.play()
    }

    /// Pluck one of the six strings (0 = low E … 5 = high e) at a given pitch.
    func pluckString(_ index: Int, midi: Int, velocity: Float = 0.8) {
        guard stringPlayers.indices.contains(index), startEngine() else { return }
        let samples = bank.randomPluck(midi: midi).map { $0 * 0.45 * velocity }
        guard let buffer = makeBuffer(samples) else { return }
        let player = stringPlayers[index]
        player.stop()
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        player.play()
    }

    /// A short metallic click, for the capo snapping shut.
    func playClick() {
        guard startEngine() else { return }
        let sampleRate = 44_100.0
        let count = Int(0.07 * sampleRate)
        var rng = SplitMix64(seed: 3)
        var samples = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let ring = exp(-t * 85) * (0.55 * sin(2 * .pi * 2300 * t) + 0.3 * sin(2 * .pi * 3650 * t))
            let snap = Double(Float.random(in: -1...1, using: &rng)) * exp(-t * 420)
            samples[i] = Float(0.5 * ring + 0.35 * snap)
        }
        guard let buffer = makeBuffer(samples) else { return }
        previewPlayer.stop()
        previewPlayer.scheduleBuffer(buffer, at: nil, options: .interrupts)
        previewPlayer.play()
    }

    /// Pluck a single string (the tuner's reference tones).
    func playNote(midi: Int) {
        guard startEngine() else { return }
        let samples = bank.randomPluck(midi: midi).map { $0 * 0.6 }
        guard let buffer = makeBuffer(samples) else { return }
        previewPlayer.stop()
        previewPlayer.scheduleBuffer(buffer, at: nil, options: .interrupts)
        previewPlayer.play()
    }

    /// Play the chart of shapes from a given bar, strumming in `pattern` at `bpm`.
    func play(chart: ChordChart,
              capo: Int,
              pattern: StrumPattern,
              bpm: Double,
              fromMeasure: Int = 0,
              countIn: Bool) {
        play(chart: chart, capo: capo, plan: StrumPlan(pattern), bpm: bpm,
             fromMeasure: fromMeasure, countIn: countIn)
    }

    /// Play with a strumming pattern that can change partway through the song, from the
    /// top of bar `fromMeasure`, or from `fromQuarter` (any point, like the start of a line).
    func play(chart: ChordChart,
              capo: Int,
              plan: StrumPlan,
              bpm: Double,
              fromMeasure: Int = 0,
              fromQuarter: Double? = nil,
              countIn: Bool) {
        guard startEngine() else { return }
        stop()
        playToken += 1
        let token = playToken
        // The button flips to Stop straight away; sound follows as soon as it's mixed.
        isPlaying = true
        isPreparing = true

        let renderer = self.renderer
        let bank = self.bank
        Task {
            let prepared = await Self.prepare(renderer: renderer, chart: chart, capo: capo, plan: plan,
                                              bpm: bpm, fromMeasure: fromMeasure, fromQuarter: fromQuarter,
                                              countIn: countIn)
            guard token == playToken else { return }
            timeline = Playback(events: prepared.events.sorted { $0.time < $1.time }, countInDuration: prepared.countInDuration,
                                duration: prepared.duration)
            for await piece in Self.mixInPieces(prepared, renderer: renderer, bank: bank) {
                guard token == playToken, isPlaying else { break }
                guard let buffer = makeBuffer(piece) else { continue }
                enqueue(buffer)
                if isPreparing {
                    songPlayer.play()
                    isPreparing = false
                    isCountingIn = prepared.countInDuration > 0
                }
            }
        }
    }

    /// Works out every strum, off the main thread.
    @concurrent
    private static func prepare(renderer: SongRenderer, chart: ChordChart, capo: Int, plan: StrumPlan,
                                bpm: Double, fromMeasure: Int, fromQuarter: Double?,
                                countIn: Bool) async -> PreparedSong {
        renderer.prepare(chart: chart, capo: capo, plan: plan, bpm: bpm, fromMeasure: fromMeasure,
                         fromQuarter: fromQuarter, countIn: countIn)
    }

    /// Mixes the song in pieces in the background: a short first piece so sound starts
    /// right away, then bigger ones while it plays. Each piece ends just before the next
    /// unmixed strum, so everything before it is finished.
    nonisolated private static func mixInPieces(_ song: PreparedSong, renderer: SongRenderer,
                                                bank: PluckBank) -> AsyncStream<[Float]> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                var samples = [Float](repeating: 0, count: song.sampleCount)
                renderer.addClicks(song, into: &samples)
                var sent = 0
                var next = 0
                var pieceSeconds = 1.5
                while next < song.strums.count, !Task.isCancelled {
                    let pieceEnd = song.strums[next].time + pieceSeconds
                    var last = next
                    while last < song.strums.count, song.strums[last].time < pieceEnd { last += 1 }
                    renderer.mix(song, strums: next..<last, into: &samples, bank: bank)
                    next = last
                    let safe = next < song.strums.count
                        ? Int((song.strums[next].time - 0.01) * song.sampleRate)
                        : samples.count
                    let end = min(max(safe, sent), samples.count)
                    if end > sent {
                        continuation.yield(SongRenderer.limit(Array(samples[sent..<end])))
                        sent = end
                    }
                    pieceSeconds = 8
                }
                if sent < samples.count, !Task.isCancelled {
                    continuation.yield(SongRenderer.limit(Array(samples[sent...])))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Renders the notes these chords use ahead of time (in the background), so the first
    /// press of Play — or the first tap on a chord — doesn't have to wait for them.
    func warmUp(chords: [Chord], capo: Int) {
        let bank = self.bank
        Task.detached(priority: .utility) {
            bank.warm(midiNotes: chords.flatMap { SongRenderer.playbackNotes(for: $0, capo: capo) })
        }
    }

    func warmUp(chart: ChordChart, capo: Int) {
        warmUp(chords: chart.uniqueChords, capo: capo)
    }

    /// Renders single notes ahead of time (the home-screen strings, the tuner).
    func warmUp(midiNotes: ClosedRange<Int>) {
        let bank = self.bank
        Task.detached(priority: .utility) { bank.warm(midiNotes: midiNotes) }
    }

    func stop() {
        playToken += 1
        isPreparing = false
        songPlayer.stop()
        stringPlayers.forEach { $0.stop() }
        timeline = nil
        isPlaying = false
        isCountingIn = false
        isPreview = false
        currentEvent = nil
        currentEntryID = nil
    }

    /// Call ~30 times a second while the view is visible to update the playhead.
    func tick() {
        guard isPlaying, !isPreparing, let timeline else { return }
        guard let nodeTime = songPlayer.lastRenderTime,
              let playerTime = songPlayer.playerTime(forNodeTime: nodeTime) else { return }

        let seconds = Double(playerTime.sampleTime) / playerTime.sampleRate
        if seconds >= timeline.duration {
            stop()
            return
        }

        let countingIn = seconds < timeline.countInDuration
        if countingIn != isCountingIn { isCountingIn = countingIn }

        let event = countingIn ? nil : timeline.event(at: seconds)
        if event != currentEvent { currentEvent = event }
        if event?.entryID != currentEntryID { currentEntryID = event?.entryID }
    }

    // MARK: - Setup

    private func startEngine() -> Bool {
        do {
            if !isSetUp {
                configureTone()
                engine.attach(instrumentBus)
                engine.attach(bodyEQ)
                engine.attach(room)
                for player in [songPlayer, previewPlayer] + stringPlayers {
                    engine.attach(player)
                    engine.connect(player, to: instrumentBus, format: format)
                }
                engine.connect(instrumentBus, to: bodyEQ, format: stereo)
                engine.connect(bodyEQ, to: room, format: stereo)
                engine.connect(room, to: engine.mainMixerNode, format: stereo)
                engine.prepare()
                isSetUp = true
            }
            // Same session for everything (see AudioSession), so the tuner's microphone
            // never interrupts what's playing. Plays even with the silent switch on.
            try AudioSession.activate()
            if !engine.isRunning { try engine.start() }
            lastError = nil
            return true
        } catch {
            lastError = "Audio couldn’t start: \(error.localizedDescription)"
            return false
        }
    }

    /// Shapes the raw strings into an acoustic-guitar sound: a little warmth from the
    /// "body" (around 110 and 220 Hz), a dip where strings sound harsh (~2.8 kHz),
    /// a gentle roll-off of the highest frequencies, and a touch of small-room reverb.
    private func configureTone() {
        let bands = bodyEQ.bands
        bands[0].filterType = .parametric
        bands[0].frequency = 110
        bands[0].bandwidth = 1.0
        bands[0].gain = 3
        bands[1].filterType = .parametric
        bands[1].frequency = 220
        bands[1].bandwidth = 1.0
        bands[1].gain = 2
        bands[2].filterType = .parametric
        bands[2].frequency = 2_800
        bands[2].bandwidth = 1.0
        bands[2].gain = -4
        bands[3].filterType = .lowPass
        bands[3].frequency = 6_000
        bands[3].bandwidth = 0.5
        for band in bands { band.bypass = false }
        bodyEQ.globalGain = 0

        room.loadFactoryPreset(.smallRoom)
        room.wetDryMix = 15
    }

    /// Queues a piece of the song after the ones already queued and returns right away.
    /// This is a plain (not async) function on purpose: called straight from the playback
    /// Task, Swift would offer the `async` scheduleBuffer instead, which waits until the
    /// piece has finished playing and would leave gaps between pieces.
    private func enqueue(_ buffer: AVAudioPCMBuffer) {
        songPlayer.scheduleBuffer(buffer, at: nil, options: [])
    }

    private func makeBuffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        samples.withUnsafeBufferPointer { source in
            if let base = source.baseAddress {
                channel.update(from: base, count: samples.count)
            }
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }
}
