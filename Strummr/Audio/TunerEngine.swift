//
//  TunerEngine.swift
//  Strummr
//
//  Listens to the microphone and reports the pitch for the tuner screen.
//  Audio arrives on a background audio thread; each slice is analyzed there
//  and the result is passed to the main actor through an AsyncStream.
//

import AVFoundation
import Observation

@MainActor
@Observable
final class TunerEngine {
    enum Status: Equatable {
        case idle, listening, permissionDenied, failed(String)
    }

    private(set) var status: Status = .idle
    /// Smoothed frequency of the note being played (nil when quiet).
    private(set) var frequency: Double?
    /// How sharp (+) or flat (−) the note is, in cents, relative to `target`.
    private(set) var cents: Double = 0
    /// The string being tuned: chosen by the player, or detected automatically.
    private(set) var detectedString: GuitarString?

    /// When set, the tuner measures against this string instead of auto-detecting.
    var lockedString: GuitarString?

    var target: GuitarString? { lockedString ?? detectedString }
    var isInTune: Bool { frequency != nil && abs(cents) <= 5 }

    private let engine = AVAudioEngine()
    @ObservationIgnored private var listenTask: Task<Void, Never>?
    @ObservationIgnored private var recent: [Double] = []
    @ObservationIgnored private var lastHeard = Date.distantPast

    // MARK: - Start / stop

    func start() async {
        guard status != .listening else { return }
        guard await Self.requestMicrophoneAccess() else {
            status = .permissionDenied
            return
        }

        do {
            // The app's one audio session already allows recording (see AudioSession),
            // so turning the microphone on doesn't interrupt anything that's playing.
            try AudioSession.activate()

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                status = .failed("No microphone found.")
                return
            }

            let detector = PitchDetector(sampleRate: format.sampleRate)
            let (stream, continuation) = AsyncStream.makeStream(of: PitchReading?.self,
                                                                bufferingPolicy: .bufferingNewest(1))

            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 4096, format: format,
                             block: Self.makeTap(detector: detector, continuation: continuation))

            engine.prepare()
            try engine.start()
            status = .listening

            listenTask = Task { [weak self] in
                for await reading in stream {
                    guard let self else { return }
                    self.handle(reading)
                }
            }
        } catch {
            status = .failed("Couldn’t start the microphone: \(error.localizedDescription)")
        }
    }

    var isListening: Bool { status == .listening }

    func stop() {
        guard status == .listening else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        listenTask?.cancel()
        listenTask = nil
        if status == .listening { status = .idle }
        frequency = nil
        recent.removeAll()
    }

    // MARK: - Readings

    private func handle(_ reading: PitchReading?) {
        guard let reading, reading.clarity > 0.75 else {
            // Hold the last note briefly so the needle doesn't flicker between plucks.
            if Date().timeIntervalSince(lastHeard) > 1.2 {
                frequency = nil
                recent.removeAll()
            }
            return
        }
        lastHeard = Date()

        // A median of the last few readings ignores the odd glitch.
        recent.append(reading.frequency)
        if recent.count > 5 { recent.removeFirst() }
        let median = recent.sorted()[recent.count / 2]

        // If the note jumped (a different string), start fresh instead of gliding.
        if let current = frequency, abs(TunerMath.midi(ofFrequency: median) - TunerMath.midi(ofFrequency: current)) > 0.6 {
            recent = [reading.frequency]
            frequency = reading.frequency
        } else if let current = frequency {
            frequency = current + (median - current) * 0.35
        } else {
            frequency = median
        }

        guard let frequency else { return }
        detectedString = TunerMath.nearestString(to: frequency)
        if let target {
            cents = max(-50, min(50, TunerMath.cents(frequency, from: target.midi)))
        }
    }

    /// Built outside the main actor on purpose: the tap runs on the audio thread.
    nonisolated private static func makeTap(detector: PitchDetector,
                                            continuation: AsyncStream<PitchReading?>.Continuation) -> AVAudioNodeTapBlock {
        { buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            continuation.yield(detector.detect(samples))
        }
    }

    // MARK: - Permission

    static func requestMicrophoneAccess() async -> Bool {
        #if os(iOS)
        return await AVAudioApplication.requestRecordPermission()
        #else
        return await AVCaptureDevice.requestAccess(for: .audio)
        #endif
    }
}
