//
//  ChordDiagramView.swift
//  Strummr
//
//  A classic chord box: six strings, five frets, dots for fingers,
//  × for muted strings, ○ for open strings, and a bar for barre chords.
//

import SwiftUI

struct ChordDiagramView: View {
    let name: String
    let chord: Chord
    var highlighted = false
    /// Optional small line under the name, e.g. "minor 7th".
    var caption: String? = nil

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 1) {
                Text(name)
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let caption {
                    Text(caption)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            if let voicing = GuitarVoicings.voicing(for: chord) {
                FretboardDiagram(voicing: voicing)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 76, height: 96)
            } else {
                Text("No diagram yet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(width: 76, height: 96)
            }
        }
        .frame(width: 100)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(highlighted ? Theme.accent.opacity(0.22) : Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(highlighted ? Theme.accent : Theme.line.opacity(0.7), lineWidth: highlighted ? 2 : 1)
        )
        .contentShape(Rectangle())
    }
}

struct FretboardDiagram: View {
    let voicing: GuitarVoicing
    private let fretCount = 5

    var body: some View {
        Canvas { context, size in
            let top: CGFloat = 16      // room for × and ○ above the nut
            let left: CGFloat = 14     // room for the starting fret number
            let right: CGFloat = 6
            let bottom: CGFloat = 4
            let width = size.width - left - right
            let height = size.height - top - bottom
            let stringGap = width / 5
            let fretGap = height / CGFloat(fretCount)
            let firstFret = voicing.firstFret

            func x(_ string: Int) -> CGFloat { left + CGFloat(string) * stringGap }
            func y(forFret fret: Int) -> CGFloat { top + (CGFloat(fret - firstFret) + 0.5) * fretGap }

            // Strings
            for string in 0..<6 {
                var path = Path()
                path.move(to: CGPoint(x: x(string), y: top))
                path.addLine(to: CGPoint(x: x(string), y: top + height))
                context.stroke(path, with: .foreground, lineWidth: 1)
            }

            // Frets (thick nut when the shape starts at fret 1)
            for fret in 0...fretCount {
                var path = Path()
                let lineY = top + CGFloat(fret) * fretGap
                path.move(to: CGPoint(x: left, y: lineY))
                path.addLine(to: CGPoint(x: left + width, y: lineY))
                let isNut = fret == 0 && firstFret == 1
                context.stroke(path, with: .foreground, lineWidth: isNut ? 3 : 1)
            }

            if firstFret > 1 {
                context.draw(Text("\(firstFret)").font(.system(size: 9)),
                             at: CGPoint(x: left / 2 - 1, y: top + fretGap / 2))
            }

            // Muted and open strings
            for (string, fret) in voicing.frets.enumerated() {
                if fret == nil {
                    context.draw(Text("×").font(.system(size: 11)),
                                 at: CGPoint(x: x(string), y: top - 8))
                } else if fret == 0 {
                    let circle = CGRect(x: x(string) - 3.5, y: top - 11.5, width: 7, height: 7)
                    context.stroke(Path(ellipseIn: circle), with: .foreground, lineWidth: 1)
                }
            }

            // Barre
            var barreDrawn = false
            if let barre = voicing.barre {
                let barreStrings = voicing.frets.enumerated()
                    .filter { $0.element == barre }
                    .map { $0.offset }
                if let low = barreStrings.min(), let high = barreStrings.max(), high > low {
                    let rect = CGRect(x: x(low) - 5,
                                      y: y(forFret: barre) - 5,
                                      width: x(high) - x(low) + 10,
                                      height: 10)
                    context.fill(Path(roundedRect: rect, cornerRadius: 5), with: .foreground)
                    barreDrawn = true
                }
            }

            // Finger dots
            for (string, fret) in voicing.frets.enumerated() {
                guard let fret, fret > 0 else { continue }
                if barreDrawn, fret == voicing.barre { continue }
                let row = fret - firstFret
                guard row >= 0, row < fretCount else { continue }
                let center = CGPoint(x: x(string), y: y(forFret: fret))
                let dot = CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)
                context.fill(Path(ellipseIn: dot), with: .foreground)
            }
        }
        .accessibilityLabel(accessibilityDescription)
    }

    private var accessibilityDescription: String {
        let parts = zip(GuitarVoicings.stringNames, voicing.frets).map { name, fret -> String in
            guard let fret else { return "\(name) muted" }
            return fret == 0 ? "\(name) open" : "\(name) fret \(fret)"
        }
        return "Chord diagram: " + parts.joined(separator: ", ")
    }
}

#Preview {
    HStack {
        ChordDiagramView(name: "G", chord: Chord(symbol: "G")!)
        ChordDiagramView(name: "F", chord: Chord(symbol: "F")!, highlighted: true)
        ChordDiagramView(name: "C#m", chord: Chord(symbol: "C#m")!)
    }
    .padding()
}
