//
//  PitchDetector.swift
//  Strummr
//
//  Finds the pitch of a short slice of audio with the YIN algorithm
//  (de Cheveigné & Kawahara, 2002). It compares the signal with delayed
//  copies of itself; the delay where it lines up best is one period of the
//  note. Robust to a guitar's strong overtones, and accurate to a fraction
//  of a cent with parabolic refinement.
//

import Foundation

nonisolated struct PitchReading: Hashable, Sendable {
    /// Detected frequency in Hz.
    var frequency: Double
    /// 0…1, how periodic the sound was (1 = a perfectly clean tone).
    var clarity: Double
}

nonisolated struct PitchDetector: Sendable {
    var sampleRate: Double
    var minimumFrequency = 60.0      // a little below a low E (82 Hz)
    var maximumFrequency = 1200.0
    var threshold = 0.12
    /// Quieter than this (RMS) counts as silence.
    var silenceLevel: Float = 0.006

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    /// - Parameter samples: a mono slice, ideally ~4096 samples.
    func detect(_ samples: [Float]) -> PitchReading? {
        let n = samples.count
        guard n >= 256 else { return nil }

        let rms = (samples.reduce(0) { $0 + $1 * $1 } / Float(n)).squareRoot()
        guard rms >= silenceLevel else { return nil }

        let window = n / 2
        let minTau = max(2, Int(sampleRate / maximumFrequency))
        let maxTau = min(window - 2, Int(sampleRate / minimumFrequency))
        guard maxTau > minTau + 2 else { return nil }

        // 1. Difference function d(τ) = Σ (x[j] − x[j+τ])²
        var difference = [Double](repeating: 0, count: maxTau + 2)
        samples.withUnsafeBufferPointer { x in
            for tau in 1...(maxTau + 1) {
                var sum: Float = 0
                for j in 0..<window {
                    let delta = x[j] - x[j + tau]
                    sum += delta * delta
                }
                difference[tau] = Double(sum)
            }
        }

        // 2. Cumulative mean normalized difference, so the true period stands out.
        var normalized = [Double](repeating: 1, count: maxTau + 2)
        var runningSum = 0.0
        for tau in 1...(maxTau + 1) {
            runningSum += difference[tau]
            normalized[tau] = runningSum > 0 ? difference[tau] * Double(tau) / runningSum : 1
        }

        // 3. First dip below the threshold, followed down to its lowest point.
        var chosen: Int? = nil
        var tau = minTau
        while tau <= maxTau {
            if normalized[tau] < threshold {
                while tau + 1 <= maxTau, normalized[tau + 1] < normalized[tau] { tau += 1 }
                chosen = tau
                break
            }
            tau += 1
        }
        if chosen == nil {
            // No clear dip: accept the overall best only if it's reasonably clean.
            var best = minTau
            for t in minTau...maxTau where normalized[t] < normalized[best] { best = t }
            guard normalized[best] < 0.35 else { return nil }
            chosen = best
        }
        guard let period = chosen else { return nil }

        // 4. Parabolic interpolation between neighbours for sub-sample precision.
        let a = normalized[period - 1], b = normalized[period], c = normalized[period + 1]
        let denominator = a - 2 * b + c
        let shift = abs(denominator) > 1e-12 ? 0.5 * (a - c) / denominator : 0
        let refined = Double(period) + max(-1, min(1, shift))

        return PitchReading(frequency: sampleRate / refined, clarity: max(0, 1 - b))
    }
}

// MARK: - Notes and guitar strings

nonisolated struct GuitarString: Hashable, Identifiable, Sendable {
    /// 6 = low E … 1 = high e (the way guitarists number them).
    var number: Int
    var midi: Int

    var id: Int { number }
    var frequency: Double { TunerMath.frequency(ofMIDI: Double(midi)) }
    var name: String { PitchClass(midi).name(preferFlats: false) }
    /// "E2", "A2"…
    var fullName: String { name + "\(midi / 12 - 1)" }
    /// Under the button: the exact note, which also tells the two E strings apart (E2 vs E4).
    var caption: String { fullName }
    /// "low E string (6th)", "A string (5th)" … "high E string (1st)".
    var spokenName: String {
        let ordinal = ["1st", "2nd", "3rd", "4th", "5th", "6th"][max(0, min(5, number - 1))]
        let prefix = number == 6 ? "low " : (number == 1 ? "high " : "")
        return "\(prefix)\(name) string (\(ordinal))"
    }

    /// Standard tuning, low to high: E2 A2 D3 G3 B3 E4.
    static let standard: [GuitarString] = [
        GuitarString(number: 6, midi: 40), GuitarString(number: 5, midi: 45),
        GuitarString(number: 4, midi: 50), GuitarString(number: 3, midi: 55),
        GuitarString(number: 2, midi: 59), GuitarString(number: 1, midi: 64),
    ]
}

nonisolated enum TunerMath {
    static let a4 = 440.0

    static func midi(ofFrequency frequency: Double) -> Double {
        69 + 12 * log2(frequency / a4)
    }

    static func frequency(ofMIDI midi: Double) -> Double {
        a4 * pow(2, (midi - 69) / 12)
    }

    /// How far `frequency` is from `targetMIDI`, in cents (+ = sharp, − = flat).
    static func cents(_ frequency: Double, from targetMIDI: Int) -> Double {
        (midi(ofFrequency: frequency) - Double(targetMIDI)) * 100
    }

    /// The nearest note to a frequency.
    static func nearestNote(to frequency: Double) -> Int {
        Int(midi(ofFrequency: frequency).rounded())
    }

    /// The standard-tuning string the player is most likely tuning.
    static func nearestString(to frequency: Double,
                              strings: [GuitarString] = GuitarString.standard) -> GuitarString {
        let m = midi(ofFrequency: frequency)
        return strings.min { abs(Double($0.midi) - m) < abs(Double($1.midi) - m) } ?? strings[0]
    }
}
