//
//  HomeView.swift
//  Strummr
//
//  The home screen is a guitar neck. Your logo sits at the top (the splash
//  glides up and lands on it); below it, the capo imports a song (sheet music, audio or video) and
//  the bubbles, a C chord shape, take you everywhere else.
//

import SwiftUI

struct HomeView: View {
    /// Becomes true when the splash hands off; starts the neck's entrance.
    var revealed: Bool
    /// Hidden while the splash logo is gliding into its place.
    var logoVisible: Bool = true
    /// Reports where the logo sits, so the splash can land exactly on it.
    var onLogoFrame: (CGRect) -> Void = { _ in }
    var onImport: () -> Void
    var onTryDemo: () -> Void
    var onWriteSong: () -> Void
    var onLibrary: () -> Void
    var onTuner: () -> Void

    @Environment(GuitarAudioEngine.self) private var audio   // shared with the whole app (see ContentView)

    /// The four bubbles of a C shape (with the capo on fret 1), popping in this order.
    private var dots: [FretDot] {
        [
            FretDot(id: 0, string: 2, fret: 2, title: "Chords", accessibilityName: "Chord library",
                    systemImage: "books.vertical.fill",
                    tint: Theme.clayOrange, shade: Theme.clayOrangeShade, action: onLibrary),
            FretDot(id: 1, string: 4, fret: 1, title: "Write", accessibilityName: "Write a song",
                    systemImage: "music.note.list",
                    tint: Theme.retroTeal, shade: Theme.retroTealShade, action: onWriteSong),
            FretDot(id: 2, string: 1, fret: 3, title: "Tuner", accessibilityName: "Guitar tuner",
                    systemImage: "gauge.with.needle.fill",
                    tint: Theme.navy, shade: Theme.navyShade, action: onTuner),
            FretDot(id: 3, string: 5, fret: 3, title: "Demo", accessibilityName: "Try the demo song",
                    systemImage: "play.fill",
                    tint: Theme.mustard, shade: Theme.mustardShade, action: onTryDemo),
        ]
    }

    var body: some View {
        VStack(spacing: 14) {
            logo
                .padding(.top, 8)

            FretboardHome(revealed: revealed,
                          dots: dots,
                          audio: audio,
                          onImport: onImport)
        }
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .task {
            // Build every chord diagram in the background so the library opens instantly.
            Task.detached(priority: .utility) { _ = VoicingFinder.table.count }
        }
    }

    private var logo: some View {
        Group {
            if SplashView.artworkInstalled {
                Image("StrummrLogo")
                    .resizable()
                    .scaledToFit()
            } else {
                Text("Strummr")
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.logo)
            }
        }
        .aspectRatio(LogoArtwork.aspectRatio, contentMode: .fit)
        .frame(maxWidth: 240)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            onLogoFrame(frame)
        }
        .opacity(logoVisible ? 1 : 0)
        .accessibilityLabel("Strummr")
    }
}

#Preview {
    HomeView(revealed: true, onImport: {}, onTryDemo: {}, onWriteSong: {}, onLibrary: {}, onTuner: {})
        .environment(GuitarAudioEngine())
}
