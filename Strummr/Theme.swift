//
//  Theme.swift
//  Strummr
//
//  Warm, friendly colors: light tan paper, cream cards, and a deep guitar-gold accent.
//

import SwiftUI

nonisolated enum Theme {
    /// Light tan page background (#F4E7D3).
    static let background = Color(red: 0.957, green: 0.906, blue: 0.827)
    /// Cream cards (#FDF7ED).
    static let card = Color(red: 0.992, green: 0.969, blue: 0.929)
    /// Guitar-gold accent (#B07530).
    static let accent = Color(red: 0.690, green: 0.459, blue: 0.188)
    /// Darker gold for text on light backgrounds (#7E5223).
    static let accentDeep = Color(red: 0.494, green: 0.322, blue: 0.137)
    /// Warm near-black for text (#3B2A1A).
    static let ink = Color(red: 0.231, green: 0.165, blue: 0.102)
    /// Soft borders (#D6C2A3).
    static let line = Color(red: 0.839, green: 0.761, blue: 0.639)
    /// The logo's brown (#8D672C), so the drawn logo matches the artwork exactly.
    static let logo = Color(red: 0.553, green: 0.404, blue: 0.173)
    /// Soft sage green for secondary icons (#6E8B57).
    static let sage = Color(red: 0.431, green: 0.545, blue: 0.341)
    /// Warm clay for secondary icons (#B8613C).
    static let clay = Color(red: 0.722, green: 0.380, blue: 0.235)
    /// Muted slate blue for secondary icons (#5B7186).
    static let slate = Color(red: 0.357, green: 0.443, blue: 0.525)

    // Retro poster palette (home screen guitar)
    /// Guitar body (#221D1B).
    static let charcoal = Color(red: 0.133, green: 0.114, blue: 0.106)
    /// Strings, frets, nut on the charcoal guitar (#F4EBD8 / #E3D3B4).
    static let cream = Color(red: 0.957, green: 0.922, blue: 0.847)
    static let creamDeep = Color(red: 0.890, green: 0.827, blue: 0.706)
    /// Each bubble color has a darker "shade" for the lip underneath it.
    static let retroRed = Color(red: 0.659, green: 0.196, blue: 0.227)        // #A8323A
    static let retroRedShade = Color(red: 0.494, green: 0.133, blue: 0.161)   // #7E2229
    static let retroTeal = Color(red: 0.306, green: 0.545, blue: 0.502)       // #4E8B80
    static let retroTealShade = Color(red: 0.216, green: 0.412, blue: 0.376)  // #376960
    static let navy = Color(red: 0.204, green: 0.314, blue: 0.420)            // #34506B
    static let navyShade = Color(red: 0.133, green: 0.220, blue: 0.302)       // #22384D
    static let mustard = Color(red: 0.788, green: 0.541, blue: 0.118)         // #C98A1E
    static let mustardShade = Color(red: 0.604, green: 0.408, blue: 0.071)    // #9A6812
    static let clayOrange = Color(red: 0.784, green: 0.392, blue: 0.227)      // #C8643A
    static let clayOrangeShade = Color(red: 0.604, green: 0.290, blue: 0.157) // #9A4A28
    /// Cartoon guitar: a lighter charcoal face inside a thick dark outline.
    static let cartoonFace = Color(red: 0.227, green: 0.200, blue: 0.188)     // #3A3330
    static let cartoonRim = Color(red: 0.082, green: 0.071, blue: 0.063)      // #151210
    /// The home-screen guitar (from the Figma headstock).
    static let headstockWood = Color(red: 0.325, green: 0.098, blue: 0.051)   // #53190D
    static let headstockShadow = Color(red: 0.239, green: 0.063, blue: 0.039) // #3D100A
    static let rosewood = Color(red: 0.180, green: 0.090, blue: 0.059)        // #2E170F
    static let bone = Color(red: 0.925, green: 0.875, blue: 0.741)            // #ECDFBD
    static let stringSteel = Color(red: 0.812, green: 0.812, blue: 0.812)     // #CFCFCF
    static let trussBlack = Color(red: 0.090, green: 0.106, blue: 0.118)      // #171B1E
    static let trussEdge = Color(red: 0.988, green: 0.976, blue: 0.961)       // #FCF9F5
    /// Brushed steel for the capo.
    static let steelLight = Color(red: 0.945, green: 0.953, blue: 0.965)      // #F1F3F6
    static let steel = Color(red: 0.788, green: 0.804, blue: 0.831)           // #C9CDD4
    static let steelDark = Color(red: 0.608, green: 0.631, blue: 0.671)       // #9BA1AB
    static let steelShade = Color(red: 0.494, green: 0.518, blue: 0.557)      // #7E848E
}

extension View {
    /// Cream rounded card with a soft border.
    func card(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line.opacity(0.7)))
    }

    /// Tan page background behind the whole screen.
    func tanBackground() -> some View {
        self.background(Theme.background.ignoresSafeArea())
    }
}

/// Buttons that gently shrink when pressed.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
