//
//  TunerView.swift
//  Strummr
//
//  Guitar tuner. The microphone stays off until you press Tune my guitar; then
//  Strummr walks you through the six strings in order, E A D G B E (6th to 1st),
//  moving on by itself once each one holds in tune. Tap any string to hear its exact
//  note (E2 A2 D3 G3 B3 E4) and tune that one. Green zone = within 5 cents.
//

import SwiftUI
#if os(iOS)
import UIKit
#endif

struct TunerView: View {
    @State private var tuner = TunerEngine()
    /// Guided mode: tune the strings one by one, low E to high E.
    @State private var guided = true
    @State private var tuned: Set<Int> = []
    @State private var holdTask: Task<Void, Never>?
    @Environment(GuitarAudioEngine.self) private var audio   // shared with the whole app (see ContentView)
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                statusBanner

                if tuner.isListening {
                    guideBanner
                } else {
                    startCard
                }

                noteReadout

                TunerGauge(cents: tuner.cents,
                           isActive: tuner.frequency != nil,
                           isInTune: tuner.isInTune)
                    .frame(height: 190)
                    .padding(.horizontal, 8)

                stringPicker

                Text("Pluck one string at a time and let it ring. Tap a string to hear its exact note and tune that string.")
                    .font(.footnote)
                    .foregroundStyle(Theme.ink.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            .padding()
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .tanBackground()
        .navigationTitle("Tuner")
        .toolbar {
            if tuner.isListening {
                ToolbarItem(placement: .primaryAction) {
                    Button("Stop listening", systemImage: "mic.slash") { stopListening() }
                }
            }
        }
        .onChange(of: tuner.isInTune) { _, inTune in
            if inTune { holdInTune() }
        }
        .onDisappear {
            holdTask?.cancel()
            tuner.stop()
            audio.stop()
        }
        .sensoryFeedback(.success, trigger: tuner.isInTune) { wasInTune, isInTune in
            !wasInTune && isInTune
        }
    }

    // MARK: - Note readout

    private var noteReadout: some View {
        VStack(spacing: 6) {
            if let frequency = tuner.frequency {
                let note = TunerMath.nearestNote(to: frequency)
                HStack(alignment: .lastTextBaseline, spacing: 2) {
                    Text(PitchClass(note).name(preferFlats: false))
                        .font(.system(size: 96, weight: .bold, design: .rounded))
                    Text("\(note / 12 - 1)")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .opacity(0.5)
                }
                .foregroundStyle(tuner.isInTune ? Theme.sage : Theme.ink)
                .contentTransition(.numericText())

                Text(String(format: "%.1f Hz", frequency))
                    .font(.system(.subheadline, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.ink.opacity(0.55))

                Label(guidance.text, systemImage: guidance.symbol)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(tuner.isInTune ? Theme.sage : Theme.clay)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Capsule().fill((tuner.isInTune ? Theme.sage : Theme.clay).opacity(0.12)))
            } else {
                Text("–")
                    .font(.system(size: 96, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.line)
                Text(tuner.isListening ? "Listening… play a string" : "Microphone is off")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Theme.ink.opacity(0.5))
            }
        }
        .frame(minHeight: 200)
        .animation(.easeOut(duration: 0.15), value: tuner.isInTune)
    }

    private var guidance: (text: String, symbol: String) {
        let stringName = tuner.target.map { "\($0.name) string" } ?? "string"
        if tuner.isInTune { return ("\(stringName) in tune", "checkmark.circle.fill") }
        if tuner.cents < 0 { return ("Tune up · \(Int(abs(tuner.cents).rounded())) cents flat", "arrow.up") }
        return ("Tune down · \(Int(tuner.cents.rounded())) cents sharp", "arrow.down")
    }

    // MARK: - Strings

    private var stringPicker: some View {
        VStack(spacing: 12) {
            // Low to high, the way they sit on the guitar: E A D G B E (6th → 1st).
            HStack(spacing: 8) {
                ForEach(GuitarString.standard) { string in
                    StringButton(string: string,
                                 isTarget: tuner.target == string && tuner.frequency != nil,
                                 isLocked: tuner.lockedString == string,
                                 isTuned: tuned.contains(string.number)) {
                        select(string)
                    }
                }
            }

            if tuner.isListening {
                Button {
                    guided = false
                    tuner.lockedString = nil
                } label: {
                    Label(tuner.lockedString == nil ? "Finding the string by ear" : "Tuning the \(tuner.lockedString!.spokenName) · tap to find it by ear",
                          systemImage: tuner.lockedString == nil ? "wand.and.stars" : "lock.fill")
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                        .foregroundStyle(Theme.accentDeep)
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    // MARK: - Starting and guiding

    private var startCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "mic.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Button {
                startTuning()
            } label: {
                Label("Tune my guitar", systemImage: "tuningfork")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Text("Strummr listens through the microphone only while you're tuning, and walks you through each string from low E to high E.")
                .font(.footnote)
                .foregroundStyle(Theme.ink.opacity(0.6))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    @ViewBuilder
    private var guideBanner: some View {
        if guided, let string = tuner.lockedString {
            HStack(spacing: 12) {
                Text("\(string.number)")
                    .font(.system(.title2, design: .rounded, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.accent))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tune the \(string.spokenName)")
                        .font(.system(.headline, design: .rounded))
                    Text("Pluck it and turn its peg until the needle sits in the green.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .card()
        } else if tuned.count == GuitarString.standard.count {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title)
                    .foregroundStyle(Theme.sage)
                VStack(alignment: .leading, spacing: 2) {
                    Text("All six strings are in tune")
                        .font(.system(.headline, design: .rounded))
                    Text("Keep playing to check any string.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button("Again") { startGuide() }
                    .buttonStyle(.bordered)
            }
            .card()
        }
    }

    private func startTuning() {
        Task {
            await tuner.start()
            if tuner.isListening { startGuide() }
        }
    }

    private func startGuide() {
        tuned = []
        guided = true
        tuner.lockedString = GuitarString.standard.first
    }

    private func stopListening() {
        holdTask?.cancel()
        tuner.stop()
        tuner.lockedString = nil
    }

    /// Tapping a string plays its exact note and tunes that string.
    private func select(_ string: GuitarString) {
        audio.playNote(midi: string.midi)
        tuner.lockedString = string
        tuned.remove(string.number)
    }

    /// In guided mode, a string that stays in tune for a moment is done; move to the next one.
    private func holdInTune() {
        guard guided, tuner.isListening, let string = tuner.lockedString else { return }
        holdTask?.cancel()
        holdTask = Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, tuner.isInTune, tuner.lockedString == string else { return }
            tuned.insert(string.number)
            let next = GuitarString.standard.first { !tuned.contains($0.number) }
            tuner.lockedString = next
            if next == nil { guided = false }
        }
    }

    // MARK: - Problems

    @ViewBuilder
    private var statusBanner: some View {
        switch tuner.status {
        case .permissionDenied:
            VStack(spacing: 10) {
                Image(systemName: "mic.slash.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Theme.clay)
                Text("Strummr needs the microphone to hear your guitar.")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Button("Open Settings") { openMicrophoneSettings() }
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
            .card()
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.clay)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
        default:
            EmptyView()
        }
    }

    private func openMicrophoneSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            openURL(url)
        }
        #endif
    }
}

// MARK: - Gauge

/// A semicircle from −50 to +50 cents with a needle; the green zone is ±5 cents.
struct TunerGauge: View {
    let cents: Double
    let isActive: Bool
    let isInTune: Bool

    /// The needle swings ±70° from straight up.
    private static let sweep = 70.0

    private static func angle(_ cents: Double) -> Double {
        max(-1, min(1, cents / 50)) * sweep
    }

    private static func point(center: CGPoint, radius: CGFloat, degrees: Double) -> CGPoint {
        let r = degrees * .pi / 180
        return CGPoint(x: center.x + radius * CGFloat(sin(r)), y: center.y - radius * CGFloat(cos(r)))
    }

    var body: some View {
        GeometryReader { geo in
            let radius = min(geo.size.width / 2, geo.size.height) - 12
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height - 8)
            let needleLength = radius - 10
            let needleColor = !isActive ? Theme.line : (isInTune ? Theme.sage : Theme.clay)

            ZStack {
                Canvas { context, _ in
                    // Green "in tune" zone.
                    var zone = Path()
                    let steps = 20
                    for i in 0...steps {
                        let d = Self.angle(-5) + (Self.angle(5) - Self.angle(-5)) * Double(i) / Double(steps)
                        let p = Self.point(center: center, radius: radius - 6, degrees: d)
                        if i == 0 { zone.move(to: p) } else { zone.addLine(to: p) }
                    }
                    context.stroke(zone, with: .color(Theme.sage.opacity(isInTune ? 0.6 : 0.3)),
                                   style: StrokeStyle(lineWidth: 12, lineCap: .round))

                    // Tick marks every 5 cents, longer at 0 and ±25 / ±50.
                    for c in stride(from: -50, through: 50, by: 5) {
                        let major = c % 25 == 0
                        let d = Self.angle(Double(c))
                        var tick = Path()
                        tick.move(to: Self.point(center: center, radius: radius - (major ? 22 : 14), degrees: d))
                        tick.addLine(to: Self.point(center: center, radius: radius, degrees: d))
                        context.stroke(tick,
                                       with: .color(c == 0 ? Theme.sage : Theme.ink.opacity(major ? 0.55 : 0.25)),
                                       style: StrokeStyle(lineWidth: c == 0 ? 3 : (major ? 2 : 1.2), lineCap: .round))
                    }

                    // ♭ and ♯ at the ends.
                    context.draw(Text("♭").font(.title2.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.5)),
                                 at: Self.point(center: center, radius: radius + 4, degrees: -Self.sweep - 12))
                    context.draw(Text("♯").font(.title2.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.5)),
                                 at: Self.point(center: center, radius: radius + 4, degrees: Self.sweep + 12))
                }

                // Needle
                Capsule()
                    .fill(needleColor)
                    .frame(width: 5, height: needleLength)
                    .rotationEffect(.degrees(isActive ? Self.angle(cents) : 0), anchor: .bottom)
                    .position(x: center.x, y: center.y - needleLength / 2)
                    .animation(.spring(response: 0.3, dampingFraction: 0.75), value: cents)
                    .animation(.easeOut(duration: 0.2), value: isActive)

                Circle()
                    .fill(needleColor)
                    .frame(width: 18, height: 18)
                    .position(center)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(isActive ? "\(Int(cents.rounded())) cents" : "No note")
    }
}

// MARK: - String button

struct StringButton: View {
    let string: GuitarString
    let isTarget: Bool
    let isLocked: Bool
    var isTuned = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(string.name)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(isTarget || isLocked ? Theme.accent : Theme.background))
                    .overlay(Circle().strokeBorder(isLocked ? Theme.accentDeep : Theme.line, lineWidth: isLocked ? 3 : 1))
                    .foregroundStyle(isTarget || isLocked ? Color.white : Theme.ink)
                    .overlay(alignment: .topTrailing) {
                        if isTuned {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white, Theme.sage)
                                .offset(x: 4, y: -4)
                        }
                    }
                Text(string.caption)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Theme.ink.opacity(0.5))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(string.spokenName), \(string.fullName)\(isTuned ? ", in tune" : "")\(isLocked ? ", selected" : "")")
    }
}

#Preview {
    NavigationStack { TunerView() }
        .environment(GuitarAudioEngine())
}
