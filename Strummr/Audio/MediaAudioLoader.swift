//
//  MediaAudioLoader.swift
//  Strummr
//
//  Gets the sound out of an audio or video file (mp4, mov, m4a, mp3, wav, aiff…)
//  as mono samples at 22,050 Hz, ready for AudioChordAnalyzer.
//
//  Only files the user picks are read. Strummr doesn't download from YouTube or
//  other streaming services (that's against their terms and App Store rules).
//

import AVFoundation
import CoreMedia
import UniformTypeIdentifiers
import Foundation

nonisolated enum MediaAudioLoader {
    /// Up to 10 minutes is analyzed.
    static let maxSeconds = 600.0

    nonisolated enum LoadError: LocalizedError {
        case noAudioTrack
        case unreadable(String?)

        var errorDescription: String? {
            switch self {
            case .noAudioTrack:
                "That file doesn’t have any sound in it."
            case .unreadable(let reason):
                "Strummr couldn’t read the sound in that file." + (reason.map { " (\($0))" } ?? "")
            }
        }
    }

    static func loadMono(url: URL,
                         sampleRate: Double = AudioChordAnalyzer.sampleRate,
                         maxSeconds: Double = maxSeconds) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = tracks.first else { throw LoadError.noAudioTrack }

        let reader = try AVAssetReader(asset: asset)
        // Let AVFoundation decode, mix down to mono and resample in one go.
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw LoadError.unreadable(nil) }
        reader.add(output)
        guard reader.startReading() else {
            throw LoadError.unreadable(reader.error?.localizedDescription)
        }

        let limit = Int(maxSeconds * sampleRate)
        var samples: [Float] = []
        samples.reserveCapacity(min(limit, 3 * 60 * Int(sampleRate)))
        while samples.count < limit, let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            let count = length / MemoryLayout<Float>.size
            guard count > 0 else { continue }
            var chunk = [Float](repeating: 0, count: count)
            let status = chunk.withUnsafeMutableBytes { raw in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * MemoryLayout<Float>.size,
                                           destination: raw.baseAddress!)
            }
            guard status == kCMBlockBufferNoErr else { continue }
            samples.append(contentsOf: chunk)
        }

        if reader.status == .reading { reader.cancelReading() }
        if reader.status == .failed {
            throw LoadError.unreadable(reader.error?.localizedDescription)
        }
        return samples.count > limit ? Array(samples.prefix(limit)) : samples
    }
}

/// Reads a recording and works out its chords, off the main thread.
nonisolated enum RecordingImporter {
    @concurrent
    static func chart(from url: URL, title: String? = nil) async throws -> ChordChart {
        let samples = try await MediaAudioLoader.loadMono(url: url)
        try Task.checkCancellation()
        let name = title ?? url.deletingPathExtension().lastPathComponent
        return try AudioChordAnalyzer().analyze(samples: samples, title: name)
    }

    /// File types that `chart(from:)` can open.
    static func canOpen(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .audiovisualContent)
    }
}
