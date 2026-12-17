//
//  StrumPatternView.swift
//  Strummr
//
//  The ↓ ↓ ↑ ↑ ↓ ↑ row, with the current strum lit up during playback.
//  16th-note patterns wrap onto two rows of eight.
//

import SwiftUI

struct StrumPatternView: View {
    let pattern: StrumPattern
    /// Step currently playing, or nil when stopped.
    let activeSlot: Int?

    private var isSixteenths: Bool { pattern.steps.count > 8 }
    private var size: CGFloat { isSixteenths ? 30 : 38 }

    var body: some View {
        let counts = pattern.counts
        let rows = stride(from: 0, to: pattern.steps.count, by: 8).map { start in
            Array(start..<min(start + 8, pattern.steps.count))
        }
        VStack(alignment: .leading, spacing: 10) {
            ForEach(rows, id: \.first) { row in
                HStack(spacing: isSixteenths ? 6 : 8) {
                    ForEach(row, id: \.self) { index in
                        StepBubble(step: pattern.steps[index],
                                   count: counts[index],
                                   isActive: activeSlot.map { $0 % pattern.steps.count == index } ?? false,
                                   isBeat: index % max(1, pattern.stepsPerQuarter) == 0,
                                   size: size)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pattern.isFingerpicking ? "Picking" : "Strumming") pattern \(pattern.name): \(pattern.shorthand)")
    }
}

/// One step: an arrow, an ✕ for a mute, or a dot for a rest, with its count underneath.
struct StepBubble: View {
    let step: StrumDirection?
    let count: String
    let isActive: Bool
    let isBeat: Bool
    let size: CGFloat

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(isActive ? Theme.accent : Theme.line.opacity(0.35))
                if let step {
                    Image(systemName: step.symbolName)
                        .font(.system(size: size * 0.45, weight: .bold))
                        .foregroundStyle(isActive ? Color.white : StepBubble.color(for: step))
                } else {
                    Circle()
                        .fill(isActive ? Color.white : Color.secondary)
                        .frame(width: 5, height: 5)
                }
            }
            .frame(width: size, height: size)
            .scaleEffect(isActive ? 1.12 : 1)
            .animation(.easeOut(duration: 0.08), value: isActive)

            Text(count)
                .font(.system(size: 11, weight: isBeat ? .bold : .regular, design: .rounded).monospacedDigit())
                .foregroundStyle(isBeat ? Theme.ink : Theme.ink.opacity(0.5))
        }
    }

    static func color(for step: StrumDirection) -> Color {
        switch step {
        case .down: Theme.ink
        case .up: Theme.accent
        case .ghost: Theme.ink.opacity(0.45)
        case .mute: Theme.retroRed
        case .bass, .altBass: Theme.navy
        case .string5, .string4, .string3, .string2, .string1: Theme.sage
        case .pinch: Theme.clay
        }
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 24) {
        StrumPatternView(pattern: .oldFaithful, activeSlot: 3)
        StrumPatternView(pattern: .funk16, activeSlot: nil)
    }
    .padding()
}
