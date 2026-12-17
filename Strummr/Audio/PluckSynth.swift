//
//  PluckSynth.swift
//  Strummr
//
//  A synthesized guitar string using the Karplus–Strong algorithm: fill a short
//  delay line with a "pluck", then keep feeding it back through filters. The loop
//  length sets the pitch, and the filters make the highs die away first, just like
//  a real string.
//
//  Tuned for a warm acoustic sound rather than a bright, metallic one:
//    • a soft pick (noise smoothed twice) plucked ~20% from the bridge,
//    • a low-pass filter inside the loop so the string darkens as it rings
//      (its delay is compensated so the pitch stays exact),
//    • a gentle top-end roll-off and a 2 ms fade-in to remove the click,
//    • a few slightly different "takes" per note so repeated strums sound human.
//
//  Each note/variant is rendered once and cached.
//

import Accelerate
import Foundation

/// Thread-safe: playback mixes songs in the background while taps play notes on the main thread.
nonisolated final class PluckBank: @unchecked Sendable {
    /// How many slightly different takes of each note to keep.
    static let variantCount = 3

    let sampleRate: Double
    let duration: Double
    private var cache: [Int: [Float]] = [:]
    private let lock = NSLock()

    init(sampleRate: Double = 44_100, duration: Double = 2.5) {
        self.sampleRate = sampleRate
        self.duration = duration
    }

    func pluck(midi: Int, variant: Int = 0) -> [Float] {
        let take = ((variant % Self.variantCount) + Self.variantCount) % Self.variantCount
        let key = midi * 8 + take
        if let cached = lock.withLock({ cache[key] }) { return cached }
        let rendered = Self.karplusStrong(midi: midi, sampleRate: sampleRate, duration: duration, variant: take)
        lock.withLock { cache[key] = rendered }
        return rendered
    }

    /// Renders every take of these notes ahead of time (call off the main thread), so the
    /// first strum of a song doesn't have to wait for them.
    func warm(midiNotes: some Sequence<Int>) {
        for midi in Set(midiNotes) {
            for take in 0..<Self.variantCount { _ = pluck(midi: midi, variant: take) }
        }
    }

    /// A random take of a note.
    func randomPluck(midi: Int) -> [Float] {
        pluck(midi: midi, variant: Int.random(in: 0..<Self.variantCount))
    }

    /// Renders one plucked note, normalized to a peak of 1.
    static func karplusStrong(midi: Int, sampleRate: Double, duration: Double, variant: Int = 0) -> [Float] {
        let note = min(max(midi, 24), 100)
        let frequency = 440.0 * pow(2.0, Double(note - 69) / 12.0)
        let count = max(1, Int(duration * sampleRate))
        let period = sampleRate / frequency

        // Loop low-pass: darker for the low strings, a little brighter up top.
        let smoothing = min(0.9, max(0.5, 0.5 + Double(note - 40) * 0.012))
        // The averaging filter adds half a sample of delay and the low-pass a bit more;
        // subtract both so the note stays in tune.
        let delay = period - 0.5 - onePoleDelay(smoothing: smoothing, frequency: frequency, sampleRate: sampleRate)
        let seedLength = min(count, Int(delay.rounded(.up)) + 2)
        var out = [Float](repeating: 0, count: count)

        // 1. A soft pick: noise smoothed twice.
        var generator = SplitMix64(seed: UInt64(note * 16 + variant))
        let pickSoftness: Float = note < 55 ? 0.32 : 0.42
        var smooth1: Float = 0
        var smooth2: Float = 0
        var excitation = [Float](repeating: 0, count: seedLength)
        for i in 0..<seedLength {
            let noise = Float.random(in: -1...1, using: &generator)
            smooth1 += pickSoftness * (noise - smooth1)
            smooth2 += pickSoftness * (smooth1 - smooth2)
            excitation[i] = smooth2
        }

        // 2. Plucked ~20% of the way from the bridge: this comb filter removes the
        //    harsh partials a pick right at the bridge would produce.
        let pickOffset = max(1, Int((0.2 * period).rounded()))
        if seedLength > pickOffset {
            for i in stride(from: seedLength - 1, through: pickOffset, by: -1) {
                excitation[i] -= excitation[i - pickOffset]
            }
        }
        let mean = excitation.reduce(0, +) / Float(max(1, seedLength))
        for i in 0..<seedLength { out[i] = excitation[i] - mean }

        // 3. The string: feed back through the averaging + low-pass filters with a loss.
        let t60 = max(1.0, 4.0 - Double(note - 40) * 0.07)     // low strings ring longer
        let loopGain = Float(pow(0.001, (1.0 / frequency) / t60))
        let k = Float(smoothing)
        var state: Float = 0

        // Read one period back with linear interpolation for exact tuning. The delay is
        // the same for every sample, so its whole and fractional parts are worked out once.
        let back = Int(delay.rounded(.down)) + 1
        let frac = Float(Double(back) - delay)
        out.withUnsafeMutableBufferPointer { buffer in
            guard let y = buffer.baseAddress, seedLength < count else { return }
            for n in seedLength..<count {
                let i0 = n - back
                let a = y[i0] + frac * (y[i0 + 1] - y[i0])
                let b = y[i0 - 1] + frac * (y[i0] - y[i0 - 1])
                state += k * (0.5 * (a + b) - state)
                y[n] = loopGain * state
            }
        }

        // 4. Roll off the very top end (~4.5 kHz), soften the attack, fade the tail.
        let roll = Float(exp(-2 * Double.pi * 4_500 / sampleRate))
        let attack = min(count, Int(0.002 * sampleRate))
        let fadeLength = min(count, Int(0.05 * sampleRate))
        out.withUnsafeMutableBufferPointer { y in
            guard let base = y.baseAddress else { return }
            var previous: Float = 0
            for i in 0..<count {
                previous = (1 - roll) * base[i] + roll * previous
                base[i] = previous
            }
            for i in 0..<attack {
                base[i] *= Float(0.5 - 0.5 * cos(Double.pi * Double(i) / Double(max(1, attack))))
            }
            for i in 0..<fadeLength {
                base[count - fadeLength + i] *= 1 - Float(i) / Float(fadeLength)
            }
            var peak: Float = 0
            vDSP_maxmgv(base, 1, &peak, vDSP_Length(count))
            if peak > 0 {
                var scale = 1 / peak
                vDSP_vsmul(base, 1, &scale, base, 1, vDSP_Length(count))
            }
        }
        return out
    }

    /// Phase delay, in samples, of the one-pole low-pass `y += k (x − y)` at `frequency`.
    static func onePoleDelay(smoothing k: Double, frequency: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * frequency / sampleRate
        let a = 1 - k
        let phase = -atan2(-a * sin(w), 1 - a * cos(w))
        return phase / w
    }
}

/// Small, fast, seedable random number generator.
nonisolated struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
