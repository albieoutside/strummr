//
//  LogoDrawingView.swift
//  Strummr
//
//  The Strummr logo writing itself in.
//
//  The real artwork is revealed along the pen path, so what you see is always the
//  exact logo (crisp edges, true stroke widths, tuning pegs included). The order
//  and pacing come from StrummrLogoTiming: the S first, then the guitar neck,
//  sound hole and body, then each letter, with a steady pen, a gentle ease at the
//  start and end of every stroke, and a tiny pause when the pen lifts.
//

import SwiftUI

enum LogoArtwork {
    /// Width ÷ height of the StrummrLogo artwork.
    static let aspectRatio: CGFloat = 1632.0 / 590.0
    /// Length of the drawing, matching the timing image.
    static let drawDuration: Double = 2.96
    /// Softness of the ink's leading edge (fraction of the animation).
    static let edge: Double = 0.012
}

/// Shows the logo drawn up to `progress` (0 = blank, 1 = complete).
/// Animate `progress` linearly; the pen's pacing is already in the timing image.
struct LogoRevealView: View, Animatable {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let amount = Float(min(max(progress, 0), 1) * (1 + LogoArtwork.edge))
        let edge = Float(LogoArtwork.edge)
        Image("StrummrLogo")
            .resizable()
            .scaledToFit()
            .visualEffect { content, proxy in
                content.colorEffect(
                    ShaderLibrary.strummrReveal(
                        .float(amount),
                        .float2(proxy.size),
                        .float(edge),
                        .image(Image("StrummrLogoTiming"))
                    )
                )
            }
            .accessibilityLabel("Strummr")
    }
}

#Preview {
    struct Demo: View {
        @State private var progress = 0.0
        var body: some View {
            VStack(spacing: 30) {
                LogoRevealView(progress: progress)
                    .frame(maxWidth: 440)
                Button("Draw again") {
                    progress = 0
                    withAnimation(.linear(duration: LogoArtwork.drawDuration)) { progress = 1 }
                }
            }
            .padding()
            .tanBackground()
            .onAppear {
                withAnimation(.linear(duration: LogoArtwork.drawDuration)) { progress = 1 }
            }
        }
    }
    return Demo()
}
