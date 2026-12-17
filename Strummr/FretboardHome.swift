//
//  FretboardHome.swift
//  Strummr
//
//  The home screen's guitar: the mahogany headstock from the Figma design
//  (see GuitarHeadstock.swift) on a rosewood neck with a bone nut and steel strings,
//  over red and teal retro stripes.
//
//  Entrance:
//    1. The guitar slides up, zoomed out so the whole headstock fits, and pauses.
//    2. It zooms in as it keeps scrolling, until the headstock leaves the top and
//       only the neck remains.
//    3. A graphite capo (CapoView.swift) slides in from the side and clamps onto the first fret
//       (that's "Import a Song": sheet music, audio or video).
//    4. Four bubbles pop up in a C chord shape: Write, Chords, Tuner, Demo.
//
//  Tap a bubble: its string rings, then the screen opens.
//  Swipe across the strings to strum the chord.
//

import SwiftUI

/// One bubble on the fretboard that takes you somewhere.
struct FretDot: Identifiable {
    /// The order the bubbles pop in.
    let id: Int
    /// 0 = low E … 5 = high e.
    let string: Int
    /// Fret counted from the capo (1 = first fret behind the capo).
    let fret: Int
    /// One short word shown inside the bubble.
    let title: String
    /// The full name for VoiceOver.
    let accessibilityName: String
    let systemImage: String
    /// Bubble color and the darker "lip" under it.
    let tint: Color
    let shade: Color
    let action: () -> Void
}

/// Where everything sits on the neck. The nut is at the top; frets get a little
/// closer together going down, like a real guitar.
struct NeckGeometry {
    let width: CGFloat
    let height: CGFloat
    let taper: CGFloat = 0.94
    static let fretCount = 5

    /// Where each string runs across the neck (low E first), as in the headstock artwork.
    static let stringFractions: [CGFloat] = [0.052, 0.227, 0.402, 0.598, 0.773, 0.948]
    /// String thickness in headstock design units (the neck is 284 units wide).
    static let stringWidths: [CGFloat] = [5.0, 4.6, 4.3, 4.0, 3.2, 2.8]

    /// The bone nut, in proportion with the headstock artwork.
    var nutHeight: CGFloat { width * 26 / HeadstockArt.neckWidth }

    private var firstSpace: CGFloat {
        let n = CGFloat(Self.fretCount)
        return (height - nutHeight) * (1 - taper) / (1 - pow(taper, n))
    }

    /// The y of fret wire `n` (0 = bottom edge of the nut).
    func fretY(_ n: Int) -> CGFloat {
        var y = nutHeight
        var space = firstSpace
        for _ in 0..<max(0, n) {
            y += space
            space *= taper
        }
        return y
    }

    /// The middle of the space just behind fret wire `n` (where a finger goes).
    func spaceCenter(_ n: Int) -> CGFloat {
        (fretY(n - 1) + fretY(n)) / 2
    }

    func stringX(_ string: Int) -> CGFloat {
        width * Self.stringFractions[string]
    }

    func stringWidth(_ string: Int) -> CGFloat {
        width * Self.stringWidths[string] / HeadstockArt.neckWidth
    }
}

struct FretboardHome: View {
    var revealed: Bool
    var dots: [FretDot]
    var audio: GuitarAudioEngine
    var onImport: () -> Void

    /// The capo sits on fret 1, so the dots form a C shape that sounds as C♯.
    static let capoFret = 1
    /// The C shape: fret per string relative to the capo (nil = muted).
    /// All six strings ring: low E on the 3rd fret adds a G in the bass (a full C/G).
    static let chordShape: [Int?] = [3, 3, 2, 0, 1, 3]
    static let openStrings = [40, 45, 50, 55, 59, 64]

    private enum Stage { case hidden, headstock, neck }

    @State private var stage: Stage = .hidden
    @State private var capoIn = false
    @State private var capoClamped = false
    @State private var capoPressed = false
    @State private var showDots = false
    @State private var showHint = false
    @State private var didIntroduce = false

    @State private var pluckedAt = [Date](repeating: .distantPast, count: 6)
    @State private var pluckStrength = [CGFloat](repeating: 1, count: 6)
    @State private var isVibrating = false
    @State private var vibrationGeneration = 0
    @State private var lastDragX: CGFloat?
    /// The touch began on a bubble or the capo: they play their own sound, so the strings ignore it.
    @State private var touchOnControl = false
    @State private var hapticTick = 0
    @State private var clampTick = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let viewportHeight = max(300, geo.size.height - 34)
            let neckWidth = min(geo.size.width - 120, 300)
            let neck = NeckGeometry(width: neckWidth, height: viewportHeight)
            let headSize = GuitarHeadstock.size(forNeckWidth: neckWidth)
            // The headstock is much wider than the neck (the tuner buttons stick out),
            // so it's shown zoomed out until the camera moves down to the neck.
            let zoomedOut = min(1, (geo.size.width - 16) / headSize.width,
                                viewportHeight * 0.86 / headSize.height)

            VStack(spacing: 10) {
                ZStack(alignment: .top) {
                    RetroStripes()
                        .frame(height: 64)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, viewportHeight * 0.12)

                    // The guitar column: headstock on top of the neck, zoomed and scrolled by stage.
                    VStack(spacing: 0) {
                        GuitarHeadstock(neckWidth: neckWidth)
                            .frame(width: headSize.width, height: headSize.height)

                        neckView(neck, screenWidth: geo.size.width)
                            .frame(width: neckWidth, height: viewportHeight)
                    }
                    .scaleEffect(stage == .neck ? 1 : zoomedOut, anchor: .top)
                    .offset(y: columnOffset(viewport: viewportHeight, head: headSize.height))
                }
                .frame(width: geo.size.width, height: viewportHeight, alignment: .top)
                .clipped()

                Label("Swipe across the strings to strum", systemImage: "hand.draw.fill")
                    .font(.system(.footnote, design: .rounded, weight: .heavy))
                    .foregroundStyle(Theme.charcoal.opacity(0.75))
                    .opacity(showHint ? 1 : 0)
            }
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: hapticTick)
        .sensoryFeedback(.impact(weight: .heavy), trigger: clampTick)
        .onAppear { if revealed { introduce() } }
        .onChange(of: revealed) { _, isRevealed in
            if isRevealed { introduce() }
        }
    }

    private func columnOffset(viewport: CGFloat, head: CGFloat) -> CGFloat {
        switch stage {
        case .hidden: viewport + 60            // below the screen
        case .headstock: 8                     // headstock showing, like a poster
        case .neck: -head                      // headstock scrolled away: only the neck
        }
    }

    // MARK: - Neck

    private func neckView(_ neck: NeckGeometry, screenWidth: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            FlatFretboard(neck: neck)

            strings(neck)
                .allowsHitTesting(false)

            capo(neck, screenWidth: screenWidth)

            ForEach(dots) { dot in
                BubbleButton(dot: dot, isVisible: showDots, delay: Double(dot.id) * 0.08) {
                    tap(dot)
                }
                .accessibilityLabel(dot.accessibilityName)
                .position(x: neck.stringX(dot.string),
                          y: neck.spaceCenter(Self.capoFret + dot.fret))
            }
        }
        .contentShape(Rectangle())
        .gesture(strumGesture(neck))
    }

    private func strings(_ neck: NeckGeometry) -> some View {
        TimelineView(.animation(minimumInterval: nil, paused: !isVibrating)) { timeline in
            Canvas { context, size in
                let now = timeline.date
                for s in 0..<6 {
                    let x = neck.stringX(s)
                    let thickness = neck.stringWidth(s)
                    let elapsed = now.timeIntervalSince(pluckedAt[s])
                    let amplitude = elapsed < 1.6 ? 3.6 * pluckStrength[s] * CGFloat(exp(-elapsed * 3.2)) : 0
                    let phase = sin(2 * .pi * 13 * elapsed)

                    var path = Path()
                    let length = size.height
                    let step: CGFloat = amplitude > 0.05 ? 6 : length
                    var y: CGFloat = 0
                    path.move(to: CGPoint(x: x, y: 0))
                    while y < length {
                        y = min(length, y + step)
                        let bow = amplitude * CGFloat(sin(.pi * Double(y / length))) * CGFloat(phase)
                        path.addLine(to: CGPoint(x: x + bow, y: y))
                    }
                    context.stroke(path,
                                   with: .color(Theme.stringSteel),
                                   style: StrokeStyle(lineWidth: thickness, lineCap: .round))
                }
            }
        }
    }

    // MARK: - Capo

    static let capoHeight: CGFloat = 52

    /// Where the capo bar sits: just behind the fret wire, the way a real capo does.
    private func capoCenterY(_ neck: NeckGeometry) -> CGFloat {
        let wire = neck.fretY(Self.capoFret)
        return wire - (wire - neck.fretY(Self.capoFret - 1)) * 0.4
    }

    private func capo(_ neck: NeckGeometry, screenWidth: CGFloat) -> some View {
        let barWidth = neck.width + 16
        return Button {
            capoPressed = true
            hapticTick += 1
            strumChord()
            onImport()
            Task {
                try? await Task.sleep(for: .milliseconds(220))
                withAnimation(.spring(response: 0.25, dampingFraction: 0.55)) { capoPressed = false }
            }
        } label: {
            // The graphite-and-pearl capo (CapoView.swift), fixed on fret 1 here.
            CapoView(fret: .constant(Optional(Self.capoFret)), fretSpacing: nil, height: Self.capoHeight,
                     allowsRemoving: false)
                .frame(width: barWidth, height: Self.capoHeight)
                .scaleEffect(capoPressed ? 0.97 : 1)
                .overlay(alignment: .bottom) {
                    ImportTag().offset(y: 32)
                }
        }
        .buttonStyle(.plain)
        .position(x: neck.width / 2, y: capoCenterY(neck))
        // Slides in held open (lifted, tilted, jaw stretched), then clamps down.
        .rotationEffect(.degrees(capoClamped ? 0 : (capoIn ? -2 : 8)))
        .scaleEffect(x: 1, y: capoClamped ? 1 : 1.07)
        .offset(x: capoIn ? 0 : screenWidth, y: capoClamped ? 0 : -12)
        // Hidden until it slides in, so it can't peek in while the guitar is zoomed out.
        .opacity(capoIn ? 1 : 0)
        .animation(.spring(response: 0.2, dampingFraction: 0.6), value: capoPressed)
        .accessibilityLabel("Import a song")
        .accessibilityHint("Opens sheet music, or an audio or video recording, and turns it into guitar chords")
    }

    // MARK: - Playing

    private func midi(forString s: Int, fret: Int) -> Int {
        Self.openStrings[s] + Self.capoFret + fret
    }

    private func pluck(_ s: Int, strength: CGFloat = 1, sound: Bool = true) {
        guard (0..<6).contains(s) else { return }
        pluckedAt[s] = Date()
        pluckStrength[s] = strength
        if sound, let fret = Self.chordShape[s] {
            audio.pluckString(s, midi: midi(forString: s, fret: fret), velocity: Float(0.55 + 0.45 * strength))
        }
        keepVibrating()
    }

    private func keepVibrating() {
        isVibrating = true
        vibrationGeneration += 1
        let generation = vibrationGeneration
        Task {
            try? await Task.sleep(for: .seconds(1.7))
            if generation == vibrationGeneration { isVibrating = false }
        }
    }

    private func strumChord() {
        Task {
            for s in 0..<6 {
                pluck(s, strength: 0.9)
                try? await Task.sleep(for: .milliseconds(22))
            }
        }
    }

    private func tap(_ dot: FretDot) {
        hapticTick += 1
        pluckedAt[dot.string] = Date()
        pluckStrength[dot.string] = 1
        audio.pluckString(dot.string, midi: midi(forString: dot.string, fret: dot.fret))
        keepVibrating()
        Task {
            try? await Task.sleep(for: .milliseconds(180))
            dot.action()
        }
    }

    /// Drag across the strings to strum; touch near a string to pluck it.
    private func strumGesture(_ neck: NeckGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let x = value.location.x
                if lastDragX == nil {
                    touchOnControl = isOnControl(value.startLocation, neck: neck)
                }
                // A tap on a bubble already plucks its string; plucking it again here
                // restarts the note and makes it sound cut off.
                if touchOnControl {
                    lastDragX = x
                    return
                }
                if let last = lastDragX {
                    for s in 0..<6 {
                        let sx = neck.stringX(s)
                        if (last < sx && x >= sx) || (last > sx && x <= sx) {
                            let speed = min(1, abs(x - last) / 18)
                            pluck(s, strength: 0.5 + 0.5 * speed)
                            hapticTick += 1
                        }
                    }
                } else if let nearest = (0..<6).min(by: { abs(neck.stringX($0) - x) < abs(neck.stringX($1) - x) }),
                          abs(neck.stringX(nearest) - x) < 14 {
                    pluck(nearest, strength: 0.8)
                    hapticTick += 1
                }
                lastDragX = x
            }
            .onEnded { _ in
                lastDragX = nil
                touchOnControl = false
            }
    }

    /// Is this point (in neck coordinates) on a visible bubble or on the capo?
    private func isOnControl(_ point: CGPoint, neck: NeckGeometry) -> Bool {
        if showDots {
            for dot in dots {
                let center = CGPoint(x: neck.stringX(dot.string), y: neck.spaceCenter(Self.capoFret + dot.fret))
                if hypot(point.x - center.x, point.y - center.y) < 40 { return true }
            }
        }
        // The capo bar and the Import tag hanging under it.
        let top = capoCenterY(neck) - Self.capoHeight / 2
        if capoIn, point.y > top - 6, point.y < top + Self.capoHeight + 40 { return true }
        return false
    }

    // MARK: - Entrance

    private func introduce() {
        guard !didIntroduce else { return }
        didIntroduce = true

        if reduceMotion {
            stage = .neck
            capoIn = true
            capoClamped = true
            showDots = true
            showHint = true
            return
        }

        Task {
            // 1. Slide up, headstock first, and pause on it.
            withAnimation(.spring(response: 0.7, dampingFraction: 0.86)) { stage = .headstock }
            try? await Task.sleep(for: .milliseconds(900))
            // 2. Keep scrolling until only the neck is left.
            withAnimation(.easeInOut(duration: 0.85)) { stage = .neck }
            try? await Task.sleep(for: .milliseconds(820))
            // 3. The capo slides in from the side, held open…
            withAnimation(.easeOut(duration: 0.45)) { capoIn = true }
            try? await Task.sleep(for: .milliseconds(470))
            // …then the lever swings shut and the bar bites down on the strings.
            withAnimation(.spring(response: 0.24, dampingFraction: 0.55)) { capoClamped = true }
            try? await Task.sleep(for: .milliseconds(90))
            clampTick += 1
            audio.playClick()
            for s in 0..<6 { pluck(s, strength: 0.3, sound: false) }
            try? await Task.sleep(for: .milliseconds(250))
            // 4. Bubbles pop up.
            showDots = true
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.easeOut(duration: 0.5)) { showHint = true }
        }
    }
}

// MARK: - Bubbles

/// A chunky bubble with a symbol and a one-word label, sitting on a darker lip.
struct BubbleButton: View {
    let dot: FretDot
    let isVisible: Bool
    let delay: Double
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 2) {
                Image(systemName: dot.systemImage)
                    .font(.system(size: 22, weight: .bold))
                    .frame(height: 26)
                Text(dot.title)
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
        }
        .buttonStyle(LipBubbleStyle(fill: dot.tint, lip: dot.shade, size: 66))
        .scaleEffect(isVisible ? 1 : 0.5)
        .opacity(isVisible ? 1 : 0)
        .animation(.spring(response: 0.35, dampingFraction: 0.72).delay(delay), value: isVisible)
    }
}

/// Duolingo-style press: the bubble sits on a darker lip and sinks onto it when pressed.
struct LipBubbleStyle: ButtonStyle {
    let fill: Color
    let lip: Color
    let size: CGFloat
    private let depth: CGFloat = 5

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            Circle()
                .fill(lip)
                .frame(width: size, height: size)
                .offset(y: depth)
            configuration.label
                .frame(width: size, height: size)
                .background(Circle().fill(fill))
                .overlay(alignment: .topLeading) {
                    Capsule()
                        .fill(Color.white.opacity(0.28))
                        .frame(width: size * 0.34, height: 6)
                        .rotationEffect(.degrees(-28))
                        .offset(x: size * 0.16, y: size * 0.17)
                }
                .offset(y: configuration.isPressed ? depth : 0)
        }
        .frame(width: size, height: size + depth)
        .contentShape(Circle())
        .animation(.spring(response: 0.15, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Import tag

/// The little label hanging under the home-screen capo.
struct ImportTag: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "square.and.arrow.down.fill")
                .font(.system(size: 12, weight: .bold))
            Text("Import a Song")
                .font(.system(size: 13, weight: .heavy, design: .rounded))
        }
        .foregroundStyle(Theme.charcoal)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Capsule().fill(Theme.cream))
        .overlay(Capsule().strokeBorder(Theme.charcoal, lineWidth: 2))
        .fixedSize()
        .allowsHitTesting(false)
    }
}

// MARK: - Guitar drawing

/// Red and teal retro bands behind the guitar.
struct RetroStripes: View {
    var body: some View {
        VStack(spacing: 10) {
            Theme.retroRed.frame(height: 22)
            Theme.retroTeal.frame(height: 22)
        }
        .accessibilityHidden(true)
    }
}

/// The neck: a rosewood fretboard with a bone nut, steel frets and pearl dots,
/// continuing straight on from the headstock.
struct FlatFretboard: View {
    let neck: NeckGeometry

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.rosewood))

            // Pearl inlay dots at the 3rd and 5th frets
            for fret in [3, 5] where fret <= NeckGeometry.fretCount {
                let center = CGPoint(x: size.width / 2, y: neck.spaceCenter(fret))
                let r = max(5, size.width * 0.028)
                context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)),
                             with: .color(Theme.bone))
            }

            // Steel frets with a bright top edge
            for n in 1...NeckGeometry.fretCount {
                let y = neck.fretY(n)
                context.fill(Path(CGRect(x: 0, y: y - 2.5, width: size.width, height: 5)),
                             with: .color(Theme.steelDark))
                context.fill(Path(CGRect(x: 0, y: y - 2.5, width: size.width, height: 2)),
                             with: .color(Theme.steel))
            }

            // Bone nut
            context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: neck.nutHeight)),
                         with: .color(Theme.bone))
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    struct Demo: View {
        @State private var audio = GuitarAudioEngine()
        var body: some View {
            FretboardHome(revealed: true,
                          dots: [
                            FretDot(id: 0, string: 2, fret: 2, title: "Chords", accessibilityName: "Chord library",
                                    systemImage: "books.vertical.fill", tint: Theme.clayOrange, shade: Theme.clayOrangeShade, action: {}),
                            FretDot(id: 1, string: 4, fret: 1, title: "Write", accessibilityName: "Write a song",
                                    systemImage: "music.note.list", tint: Theme.retroTeal, shade: Theme.retroTealShade, action: {}),
                            FretDot(id: 2, string: 1, fret: 3, title: "Tuner", accessibilityName: "Guitar tuner",
                                    systemImage: "gauge.with.needle.fill", tint: Theme.navy, shade: Theme.navyShade, action: {}),
                            FretDot(id: 3, string: 5, fret: 3, title: "Demo", accessibilityName: "Try the demo song",
                                    systemImage: "play.fill", tint: Theme.mustard, shade: Theme.mustardShade, action: {}),
                          ],
                          audio: audio,
                          onImport: {})
                .tanBackground()
        }
    }
    return Demo()
}
