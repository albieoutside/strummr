//
//  KeyDetector.swift
//  Strummr
//
//  Finds a song's key with the Krumhansl–Kessler key profiles: compare
//  how long each pitch class sounds against the typical profile of every
//  major and minor key, and pick the best correlation.
//

import Foundation

nonisolated struct MusicalKey: Hashable, Codable, Sendable {
    var tonic: PitchClass
    var isMinor: Bool

    /// Flat keys (F, Bb, Eb, Ab, Db and their relative minors) are spelled with flats.
    var prefersFlats: Bool {
        let relativeMajor = isMinor ? tonic.transposed(by: 3) : tonic
        let circlePosition = (relativeMajor.value * 7) % 12  // C=0, G=1, D=2 … F=11
        return (7...11).contains(circlePosition)
    }

    var name: String {
        tonic.name(preferFlats: prefersFlats) + (isMinor ? " minor" : " major")
    }

    /// The major key with this many sharps (positive) or flats (negative).
    static func major(fifths: Int) -> MusicalKey {
        MusicalKey(tonic: PitchClass(fifths * 7), isMinor: false)
    }
}

nonisolated enum KeyDetector {
    static let majorProfile = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    static let minorProfile = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]

    static func detect(in song: Song) -> MusicalKey {
        var histogram = Array(repeating: 0.0, count: 12)
        for note in song.notes { histogram[note.pitchClass.value] += note.duration }

        let candidates: [MusicalKey]
        if let fifths = song.keyFifths {
            // The key signature narrows it to a major key or its relative minor.
            let major = MusicalKey.major(fifths: fifths)
            let minor = MusicalKey(tonic: major.tonic.transposed(by: 9), isMinor: true)
            switch song.keyMode?.lowercased() {
            case "major": return major
            case "minor": return minor
            default: candidates = [major, minor]
            }
        } else {
            candidates = (0..<12).flatMap { value in
                [MusicalKey(tonic: PitchClass(value), isMinor: false),
                 MusicalKey(tonic: PitchClass(value), isMinor: true)]
            }
        }

        return candidates.max { a, b in
            correlation(histogram, profile(for: a)) < correlation(histogram, profile(for: b))
        } ?? MusicalKey(tonic: PitchClass(0), isMinor: false)
    }

    /// The key's profile rotated so index 0 is C.
    static func profile(for key: MusicalKey) -> [Double] {
        let base = key.isMinor ? minorProfile : majorProfile
        return (0..<12).map { base[PitchClass($0 - key.tonic.value).value] }
    }

    static func correlation(_ x: [Double], _ y: [Double]) -> Double {
        let meanX = x.reduce(0, +) / Double(x.count)
        let meanY = y.reduce(0, +) / Double(y.count)
        var numerator = 0.0, sumX = 0.0, sumY = 0.0
        for (a, b) in zip(x, y) {
            numerator += (a - meanX) * (b - meanY)
            sumX += (a - meanX) * (a - meanX)
            sumY += (b - meanY) * (b - meanY)
        }
        let denominator = (sumX * sumY).squareRoot()
        return denominator > 0 ? numerator / denominator : 0
    }
}
