//
//  CapoView.swift
//  Strummr
//
//  A capo that clamps across the fretboard: graphite body, chrome rim,
//  and a smooth mother-of-pearl inlay. Drag it to move it to another fret;
//  long-press (iOS) or right-click (Mac) to remove it.
//
//  On the home screen it's fixed on fret 1 (no dragging or removing) and works
//  as the Import a Song button.
//
//  Usage (vertical fretboard, nut at the top):
//
//      FretboardView()
//          .capo(fret: $capoFret, fretRange: 1...12) { n in fretWireY(n) }
//
//  `fretWireY(n)` returns the y position of fret wire n in the fretboard's
//  own coordinates (n = 0 is the nut). Set `capoFret` to nil to hide the capo.
//

import SwiftUI

// MARK: - Placement

extension View {
    /// Overlays a capo on a vertical fretboard (nut at the top).
    /// - Parameters:
    ///   - fret: The capo's fret, or nil for no capo.
    ///   - fretRange: Frets the capo can sit on.
    ///   - height: Thickness of the capo bar in points.
    ///   - overhang: How far the bar sticks out past each edge of the fretboard.
    ///   - fretWireY: The y position of fret wire `n` (0 = nut).
    func capo(
        fret: Binding<Int?>,
        fretRange: ClosedRange<Int> = 1...12,
        height: CGFloat = 52,
        overhang: CGFloat = 14,
        fretWireY: @escaping (Int) -> CGFloat
    ) -> some View {
        overlay(alignment: .topLeading) {
            GeometryReader { geo in
                if let current = fret.wrappedValue {
                    let wire = fretWireY(current)
                    let spacing = wire - fretWireY(current - 1)
                    CapoView(
                        fret: fret,
                        fretRange: fretRange,
                        fretSpacing: spacing,
                        height: height
                    )
                    .frame(width: geo.size.width + overhang * 2)
                    // Sit just behind the fret wire, the way a real capo does.
                    .position(x: geo.size.width / 2, y: wire - spacing * 0.4)
                    .transition(.scale(scale: 1.08).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.78), value: fret.wrappedValue)
    }
}

// MARK: - Capo

struct CapoView: View {
    @Binding var fret: Int?
    var fretRange: ClosedRange<Int> = 1...12
    /// Distance between fret wires, used for drag-to-move. Nil disables dragging.
    var fretSpacing: CGFloat? = nil
    var height: CGFloat = 52
    /// Offer "Remove Capo" (long-press / right-click). Off on the home screen.
    var allowsRemoving = true

    @State private var dragOffset: CGFloat = 0
    @State private var isDragging = false

    private var current: Int { fret ?? fretRange.lowerBound }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                CapoBody(cornerRadius: height * 0.32)

                PearlInlay()
                    .frame(width: min(geo.size.width * 0.38, 160), height: height * 0.40)
            }
        }
        .frame(height: height)
        .contentShape(RoundedRectangle(cornerRadius: height * 0.32, style: .continuous))
        .modifier(RemoveCapoMenu(isEnabled: allowsRemoving, remove: remove))
        .scaleEffect(isDragging ? 1.03 : 1)
        .shadow(color: .black.opacity(0.45),
                radius: isDragging ? 10 : 4,
                y: isDragging ? 8 : 3)
        .offset(y: dragOffset)
        .gesture(dragGesture)
        .sensoryFeedback(.selection, trigger: fret)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Capo")
        .accessibilityValue("Fret \(current)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(by: 1)
            case .decrement: move(by: -1)
            @unknown default: break
            }
        }
    }

    // MARK: Actions

    private func move(by steps: Int) {
        let target = min(max(current + steps, fretRange.lowerBound), fretRange.upperBound)
        guard target != fret else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) { fret = target }
    }

    private func remove() {
        withAnimation(.easeOut(duration: 0.2)) { fret = nil }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                guard fretSpacing != nil else { return }
                if !isDragging {
                    withAnimation(.easeOut(duration: 0.15)) { isDragging = true }
                }
                dragOffset = value.translation.height
            }
            .onEnded { value in
                guard let spacing = fretSpacing, spacing > 0 else { return }
                let steps = Int((value.translation.height / spacing).rounded())
                let target = min(max(current + steps, fretRange.lowerBound), fretRange.upperBound)
                // Changing the fret and clearing the offset together makes the
                // bar settle from under your finger onto the nearest fret.
                withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) {
                    fret = target
                    dragOffset = 0
                    isDragging = false
                }
            }
    }
}

// MARK: - Pieces

/// "Remove Capo" in the context menu and for VoiceOver, when removing is allowed.
private struct RemoveCapoMenu: ViewModifier {
    let isEnabled: Bool
    let remove: () -> Void

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .contextMenu {
                    Button("Remove Capo", systemImage: "xmark", role: .destructive, action: remove)
                }
                .accessibilityAction(named: "Remove capo", remove)
        } else {
            content
        }
    }
}

/// Graphite body with a fine grain and a polished chrome rim.
private struct CapoBody: View {
    var cornerRadius: CGFloat

    private var chrome: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: Color(white: 0.97), location: 0.00),
                .init(color: Color(white: 0.55), location: 0.22),
                .init(color: Color(white: 0.92), location: 0.45),
                .init(color: Color(white: 0.35), location: 0.62),
                .init(color: Color(white: 0.85), location: 0.82),
                .init(color: Color(white: 0.50), location: 1.00),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        shape
            .fill(
                LinearGradient(
                    colors: [Color(red: 0.29, green: 0.27, blue: 0.26),
                             Color(red: 0.21, green: 0.20, blue: 0.19),
                             Color(red: 0.16, green: 0.15, blue: 0.15)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(GrainTexture().clipShape(shape))
            // Inner groove just inside the chrome.
            .overlay(shape.inset(by: 4.5).stroke(Color.black.opacity(0.5), lineWidth: 1))
            // Chrome rim.
            .overlay(shape.strokeBorder(chrome, lineWidth: 3.5))
            // Specular highlight along the top edge.
            .overlay(
                shape.inset(by: 1)
                    .stroke(
                        LinearGradient(colors: [.white.opacity(0.75), .clear],
                                       startPoint: .top, endPoint: .center),
                        lineWidth: 1
                    )
            )
    }
}

/// Smooth mother-of-pearl inlay: a rounded pill where the pearl fades
/// softly into abalone tones through the middle, with no hard edges.
private struct PearlInlay: View {
    var body: some View {
        let shape = Capsule(style: .continuous)

        ZStack {
            // Pearl fading into abalone and back, slanted slightly.
            LinearGradient(
                stops: [
                    .init(color: Color(red: 0.97, green: 0.96, blue: 0.94), location: 0.00),
                    .init(color: Color(red: 0.90, green: 0.93, blue: 0.97), location: 0.28),
                    .init(color: Color(red: 0.42, green: 0.62, blue: 0.68), location: 0.43),
                    .init(color: Color(red: 0.40, green: 0.36, blue: 0.58), location: 0.50),
                    .init(color: Color(red: 0.38, green: 0.62, blue: 0.54), location: 0.57),
                    .init(color: Color(red: 0.91, green: 0.96, blue: 0.94), location: 0.72),
                    .init(color: Color(red: 0.97, green: 0.93, blue: 0.95), location: 1.00),
                ],
                startPoint: UnitPoint(x: 0, y: 0.3),
                endPoint: UnitPoint(x: 1, y: 0.7)
            )

            // Soft iridescent shimmer.
            AngularGradient(
                colors: [.pink, .mint, .cyan, .purple, .pink],
                center: UnitPoint(x: 0.3, y: 0.6)
            )
            .opacity(0.10)

            // Gentle gloss across the top half.
            LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0)],
                           startPoint: .top, endPoint: .center)
        }
        .clipShape(shape)
        // Soft inner shadow so it looks set into the body, instead of an outline.
        .overlay(
            shape
                .stroke(Color.black.opacity(0.45), lineWidth: 2)
                .blur(radius: 1.5)
                .offset(y: 0.5)
                .clipShape(shape)
        )
        // Faint light catching the bottom lip.
        .overlay(
            shape.inset(by: 0.5)
                .stroke(
                    LinearGradient(colors: [.clear, .white.opacity(0.25)],
                                   startPoint: .center, endPoint: .bottom),
                    lineWidth: 1
                )
        )
        .allowsHitTesting(false)
    }
}

/// Fine speckle grain, like the matte finish in the reference photo.
/// Seeded so it looks the same on every redraw.
private struct GrainTexture: View {
    var body: some View {
        Canvas { context, size in
            var rng = SeededGenerator(seed: 0xCA90)
            let count = Int(size.width * size.height / 5)
            for _ in 0..<count {
                let x = CGFloat.random(in: 0..<size.width, using: &rng)
                let y = CGFloat.random(in: 0..<size.height, using: &rng)
                let alpha = Double.random(in: 0.03...0.10, using: &rng)
                let color: Color = Bool.random(using: &rng)
                    ? .white.opacity(alpha)
                    : .black.opacity(alpha * 1.6)
                context.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)), with: .color(color))
            }
        }
        .allowsHitTesting(false)
    }
}

/// SplitMix64, so the grain pattern is stable between renders.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Preview

private struct CapoDemo: View {
    @State private var capoFret: Int? = 3
    private let fretCount = 7
    private let spacing: CGFloat = 92
    private let topPadding: CGFloat = 20

    private func fretWireY(_ n: Int) -> CGFloat { topPadding + CGFloat(n) * spacing }

    var body: some View {
        VStack(spacing: 20) {
            fretboard
                .frame(width: 260, height: topPadding + CGFloat(fretCount) * spacing)
                .capo(fret: $capoFret, fretRange: 1...12) { fretWireY($0) }

            if capoFret == nil {
                Button("Add capo") { capoFret = 1 }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.08))
    }

    private var fretboard: some View {
        Canvas { context, size in
            // Rosewood.
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(
                    Gradient(colors: [Color(red: 0.30, green: 0.18, blue: 0.13),
                                      Color(red: 0.22, green: 0.13, blue: 0.10)]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: 0)
                )
            )

            // Nut.
            context.fill(Path(CGRect(x: 0, y: topPadding - 8, width: size.width, height: 8)),
                         with: .color(Color(red: 0.95, green: 0.93, blue: 0.86)))

            // Position dots.
            for n in [3, 5, 7] where n <= fretCount {
                let y = fretWireY(n) - spacing / 2
                context.fill(Path(ellipseIn: CGRect(x: size.width / 2 - 7, y: y - 7, width: 14, height: 14)),
                             with: .color(Color(white: 0.85)))
            }

            // Fret wires.
            for n in 1...fretCount {
                context.fill(Path(CGRect(x: 0, y: fretWireY(n) - 2, width: size.width, height: 4)),
                             with: .color(Color(white: 0.75)))
            }

            // Strings, low E on the left.
            let inset: CGFloat = 22
            for i in 0..<6 {
                let x = inset + CGFloat(i) * (size.width - inset * 2) / 5
                let width = 3.2 - CGFloat(i) * 0.4
                context.fill(Path(CGRect(x: x - width / 2, y: topPadding, width: width, height: size.height)),
                             with: .color(i < 3 ? Color(red: 0.78, green: 0.62, blue: 0.45) : Color(white: 0.82)))
            }
        }
    }
}

#Preview {
    CapoDemo()
}
