//
//  SplashView.swift
//  Strummr
//
//  The launch splash: on a full tan screen the Strummr logo writes itself in and
//  the tagline fades up. Then the logo glides up and settles exactly where the
//  home screen's logo sits while the splash melts away. Tap anywhere to skip.
//

import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct SplashView: View {
    /// Where the home screen's logo is (global coordinates), so the splash logo can land on it.
    var homeLogoFrame: CGRect
    var onFinished: () -> Void

    @State private var progress = 0.0
    @State private var showTagline = false
    @State private var docking = false
    @State private var ownFrame: CGRect = .zero
    @State private var didStartDocking = false
    /// Locked in once when the glide starts, so moving the logo can't change its own target.
    @State private var dockScale: CGFloat = 1
    @State private var dockOffset: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let dockDuration = 0.75

    var body: some View {
        ZStack {
            Theme.background
                .ignoresSafeArea()
                .opacity(docking ? 0 : 1)

            VStack(spacing: 22) {
                logo
                    .aspectRatio(LogoArtwork.aspectRatio, contentMode: .fit)
                    .frame(maxWidth: 520)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)      // the logo itself, before padding
                    } action: { frame in
                        // Stop measuring once the glide starts: the glide itself moves the logo.
                        if !didStartDocking { ownFrame = frame }
                    }
                    .padding(.horizontal, 36)
                    .scaleEffect(docking ? dockScale : 1)
                    .offset(docking ? dockOffset : .zero)
                    .opacity(docking && !canDock ? 0 : 1)

                Text("Turn any song into guitar chords.")
                    .font(.title3)
                    .foregroundStyle(Theme.ink.opacity(0.7))
                    .opacity(showTagline && !docking ? 1 : 0)
                    .offset(y: showTagline ? 0 : 8)
            }
            .offset(y: -20)
        }
        .contentShape(Rectangle())
        .onTapGesture { skip() }
        .allowsHitTesting(!docking)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Double-tap to skip")
        .task { await play() }
    }

    @ViewBuilder
    private var logo: some View {
        if Self.artworkInstalled {
            LogoRevealView(progress: progress)
        } else {
            Text("Strummr")
                .font(.system(size: 64, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.logo)
                .opacity(progress)
        }
    }

    // MARK: - Landing on the home logo

    private var canDock: Bool {
        ownFrame.width > 0 && homeLogoFrame.width > 0
    }

    /// Work out the glide once, from where the logo is now to where the home logo sits.
    private func lockInDockTarget() {
        guard canDock else { return }
        dockScale = homeLogoFrame.width / ownFrame.width
        dockOffset = CGSize(width: homeLogoFrame.midX - ownFrame.midX,
                            height: homeLogoFrame.midY - ownFrame.midY)
    }

    // MARK: - Sequence

    private func play() async {
        if reduceMotion {
            progress = 1
            showTagline = true
            try? await Task.sleep(for: .milliseconds(900))
            await dock()
            return
        }

        try? await Task.sleep(for: .milliseconds(300))
        // The pen's pacing is baked into the timing image, so progress runs linearly.
        withAnimation(.linear(duration: LogoArtwork.drawDuration)) { progress = 1 }
        try? await Task.sleep(for: .seconds(LogoArtwork.drawDuration - 0.15))
        withAnimation(.easeOut(duration: 0.5)) { showTagline = true }
        try? await Task.sleep(for: .milliseconds(900))   // let it breathe
        await dock()
    }

    private func skip() {
        Task {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { progress = 1 }
            await dock()
        }
    }

    private func dock() async {
        guard !didStartDocking else { return }
        didStartDocking = true
        lockInDockTarget()
        if reduceMotion || !canDock {
            withAnimation(.easeInOut(duration: 0.5)) { docking = true }
            try? await Task.sleep(for: .milliseconds(500))
        } else {
            withAnimation(.spring(response: dockDuration, dampingFraction: 0.9)) { docking = true }
            try? await Task.sleep(for: .seconds(dockDuration))
        }
        onFinished()
    }

    /// True when the StrummrLogo image is in Assets.
    static let artworkInstalled: Bool = {
        #if os(macOS)
        return NSImage(named: "StrummrLogo") != nil
        #else
        return UIImage(named: "StrummrLogo") != nil
        #endif
    }()
}

#Preview {
    SplashView(homeLogoFrame: .zero, onFinished: {})
}
