//
//  SongBarsView.swift
//  Strummr
//
//  The song builder's Bars tab: every bar with its chords (colored bands) over the
//  strums that will actually play. Tap a chord to change when it comes in —
//  anywhere from 2 beats early to a beat late (¼-beat steps when the strumming is
//  in 16ths). ½ beat early is the classic push, landing on the "&" before the beat. Pushed chords are outlined, and dashed strums
//  are the ones added so a chord change is heard even where the pattern rests.
//

import SwiftUI

struct SongBarsView: View {
    let song: UserSong
    let plan: StrumPlan
    /// What the Timing menu offers for a chord (worked out when the menu opens).
    let timingChoices: (PlacedChord) -> [TimingChoice]
    let onSetOffset: (UUID, Int) -> Void

    var body: some View {
        let chart = song.chordChart()
        let events = SongRenderer().strumEvents(chart: chart, plan: plan)
        let timeline = song.timeline()
        let words = chordWords()
        let stops = timeline.filter { $0.placed.isRest }.map { $0.start..<$0.end }
        let chords = timeline.map { $0.placed }
        let eventsByBar = Dictionary(grouping: events, by: \.measureIndex)

        LazyVStack(alignment: .leading, spacing: 10) {
            if chart.entries.isEmpty {
                Text("Add some chords first, then come back here to see every bar.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .card()
            }
            ForEach(chart.measures, id: \.index) { measure in
                BarCard(measure: measure,
                        entries: chart.entries(inMeasure: measure.index),
                        stops: stops,
                        events: eventsByBar[measure.index] ?? [],
                        plan: plan,
                        chords: chords,
                        words: words,
                        timingChoices: timingChoices,
                        onSetOffset: onSetOffset)
            }
        }
    }

    /// The lyric word each chord sits on, to help you find your place.
    private func chordWords() -> [UUID: String] {
        var result: [UUID: String] = [:]
        for line in song.lines {
            let words = line.words
            for chord in line.chords {
                let index = line.slot(for: chord)
                if index < words.count { result[chord.id] = words[index] }
            }
        }
        return result
    }
}

private struct BarCard: View {
    let measure: Measure
    let entries: [ChordChart.Entry]
    /// Stops (N.C.) in the song, in quarter notes.
    let stops: [Range<Double>]
    let events: [StrumEvent]
    let plan: StrumPlan
    /// Placed chords in playing order (index = chart entry ID).
    let chords: [PlacedChord]
    let words: [UUID: String]
    let timingChoices: (PlacedChord) -> [TimingChoice]
    let onSetOffset: (UUID, Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Bar \(measure.index + 1)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.ink.opacity(0.6))
                if let lyric = lyricHint {
                    Text("“\(lyric)”")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .topLeading) {
                    ForEach(stops.filter { $0.upperBound > measure.start && $0.lowerBound < measure.end }, id: \.lowerBound) { stop in
                        let from = max(stop.lowerBound, measure.start)
                        let to = min(stop.upperBound, measure.end)
                        Label("Stop", systemImage: "pause.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.ink.opacity(0.55))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(width: max(0, x(to, width) - x(from, width) - 2), height: 32)
                            .background(RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Theme.ink.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                            .offset(x: x(from, width))
                    }
                    ForEach(entries) { entry in
                        let from = max(entry.start, measure.start)
                        let to = min(entry.end, measure.end)
                        chordBand(entry, startsHere: entry.start >= measure.start - 1e-6)
                            .frame(width: max(0, x(to, width) - x(from, width) - 2), height: 32)
                            .offset(x: x(from, width))
                    }
                    ForEach(events, id: \.quarter) { event in
                        let step = plan.pattern(at: event.quarter).stepLength
                        StrumCell(event: event,
                                  count: countLabel(event.quarter - measure.start),
                                  isPlaying: false)
                            .frame(width: max(0, CGFloat(step / measure.length) * width - 2))
                            .offset(x: x(event.quarter, width), y: 38)
                    }
                    // The strum being played (only this follows the playhead).
                    BarPlayhead(measure: measure, plan: plan, width: width)
                }
            }
            .frame(height: 38 + 50)
        }
        .padding(10)
        .modifier(CurrentBarStyle(measureIndex: measure.index))
    }

    private func x(_ quarter: Double, _ width: CGFloat) -> CGFloat {
        CGFloat((quarter - measure.start) / measure.length) * width
    }

    /// "1", "&", "2"… (and "e"/"a" for 16ths).
    private func countLabel(_ offset: Double) -> String {
        let beat = Int(offset.rounded(.down))
        let fraction = offset - Double(beat)
        switch fraction {
        case ..<0.125: return "\(beat + 1)"
        case ..<0.375: return "e"
        case ..<0.625: return "&"
        default: return "a"
        }
    }

    private var lyricHint: String? {
        let starting = entries.filter { $0.start >= measure.start - 1e-6 }
        let found = starting.compactMap { entry in
            chords.indices.contains(entry.id) ? words[chords[entry.id].id] : nil
        }
        return found.isEmpty ? nil : found.joined(separator: " … ")
    }

    @ViewBuilder
    private func chordBand(_ entry: ChordChart.Entry, startsHere: Bool) -> some View {
        let placed = chords.indices.contains(entry.id) ? chords[entry.id] : nil
        let band = ChordBand(symbol: placed?.symbol ?? entry.chord.guitarSymbol,
                             offset: placed?.offsetSixteenths ?? 0,
                             dynamics: startsHere ? placed?.dynamics : nil,
                             tint: entry.id % 2 == 0 ? Theme.accent : Theme.sage,
                             isContinuation: !startsHere)
        if let placed, startsHere, entry.id > 0 {
            Menu {
                Text("When \(placed.symbol) comes in")
                TimingMenuItems(choices: { timingChoices(placed) }, current: placed.offsetSixteenths) {
                    onSetOffset(placed.id, $0)
                }
            } label: {
                band
            }
            .menuIndicator(.hidden)
            .accessibilityLabel("\(placed.symbol), \(UserSong.timingName(placed.offsetSixteenths)). Change timing.")
        } else {
            band
        }
    }
}

/// The Timing menu's items, grouped into early / on the beat / late.
struct TimingMenuItems: View {
    /// Worked out when the menu is shown, not every time the screen redraws.
    let choices: () -> [TimingChoice]
    let current: Int
    let onPick: (Int) -> Void

    var body: some View {
        let list = choices()
        Section("Early") { items(list.filter { $0.offset < 0 }) }
        items(list.filter { $0.offset == 0 })
        Section("Late") { items(list.filter { $0.offset > 0 }) }
    }

    private func items(_ list: [TimingChoice]) -> some View {
        ForEach(list) { choice in
            Button {
                onPick(choice.offset)
            } label: {
                if choice.offset == current {
                    Label(choice.title, systemImage: "checkmark")
                } else {
                    Text(choice.title)
                }
            }
            .disabled(!choice.isEnabled)
        }
    }
}

/// One chord's colored band across the bar.
struct ChordBand: View {
    let symbol: String
    let offset: Int
    var dynamics: Dynamics? = nil
    let tint: Color
    /// The chord carries over from the bar before.
    let isContinuation: Bool

    /// "−½", "+¼", "−1½"… shown on the band.
    static func shortName(_ sixteenths: Int) -> String {
        let quarters = abs(sixteenths)
        let whole = quarters / 4
        let fraction = ["", "¼", "½", "¾"][quarters % 4]
        return (sixteenths < 0 ? "−" : "+") + (whole == 0 ? fraction : "\(whole)\(fraction)")
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(isContinuation ? "(\(symbol))" : symbol)
                .font(.system(.subheadline, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !isContinuation, offset != 0 {
                Image(systemName: offset < 0 ? "arrowshape.turn.up.left.fill" : "arrowshape.turn.up.right.fill")
                    .font(.caption2)
                    .accessibilityHidden(true)
                Text(Self.shortName(offset))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let dynamics, !isContinuation {
                Text(dynamics.marking)
                    .font(.system(size: 11, weight: .heavy, design: .serif).italic())
                    .accessibilityLabel("Volume \(dynamics.title)")
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(Theme.ink)
        .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(isContinuation ? 0.12 : 0.28)))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(Theme.accentDeep,
                          style: StrokeStyle(lineWidth: offset != 0 && !isContinuation ? 2 : 0, dash: [5, 3])))
        .contentShape(Rectangle())
    }
}

/// One step of the strumming pattern: an arrow, an ✕ for a mute, or a dot for a rest.
private struct StrumCell: View {
    let event: StrumEvent
    let count: String
    let isPlaying: Bool

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(isPlaying ? Theme.accent : Theme.background)
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(event.isAddedForChordChange ? Theme.accentDeep : Theme.line.opacity(0.6),
                                  style: StrokeStyle(lineWidth: event.isAddedForChordChange ? 1.5 : 0.5,
                                                     dash: event.isAddedForChordChange ? [3, 2] : []))
                if let direction = event.direction {
                    Image(systemName: direction.symbolName)
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(isPlaying ? Color.white : StepBubble.color(for: direction))
                } else {
                    Circle()
                        .fill(isPlaying ? Color.white : Color.secondary.opacity(0.6))
                        .frame(width: 4, height: 4)
                }
            }
            .frame(height: 30)
            Text(count)
                .font(.system(size: 10, weight: count.first?.isNumber == true ? .bold : .regular, design: .rounded))
                .foregroundStyle(Theme.ink.opacity(count.first?.isNumber == true ? 0.8 : 0.45))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count): \(event.direction?.label ?? "rest")\(event.isAddedForChordChange ? ", added for the chord change" : "")")
    }
}

/// Highlights the bar being played. Only this modifier watches the playhead, so the
/// bar itself isn't rebuilt on every strum.
private struct CurrentBarStyle: ViewModifier {
    let measureIndex: Int
    @Environment(GuitarAudioEngine.self) private var audio

    func body(content: Content) -> some View {
        let isCurrent = audio.isPlaying && !audio.isPreview && audio.currentEvent?.measureIndex == measureIndex
        content
            .background(RoundedRectangle(cornerRadius: 14).fill(isCurrent ? Theme.accent.opacity(0.10) : Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isCurrent ? Theme.accent : Theme.line.opacity(0.7), lineWidth: isCurrent ? 2 : 1))
    }
}

/// The strum being played, drawn over its cell when it's in this bar.
private struct BarPlayhead: View {
    let measure: Measure
    let plan: StrumPlan
    let width: CGFloat
    @Environment(GuitarAudioEngine.self) private var audio

    var body: some View {
        if audio.isPlaying, !audio.isPreview, let event = audio.currentEvent, event.measureIndex == measure.index {
            let step = plan.pattern(at: event.quarter).stepLength
            StrumCell(event: event, count: "", isPlaying: true)
                .frame(width: max(0, CGFloat(step / measure.length) * width - 2), alignment: .top)
                .offset(x: CGFloat((event.quarter - measure.start) / measure.length) * width, y: 38)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
