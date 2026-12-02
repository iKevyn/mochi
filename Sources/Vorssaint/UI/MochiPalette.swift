// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Shared look & feel: brand colors, card styling and the brand mark.
/// Fork: the Mochi rebrand's colors.
enum Mochi {
    static let action = Color(red: 0.545, green: 0.424, blue: 1.0)      // #8B6CFF
    static let actionTop = Color(red: 0.647, green: 0.545, blue: 1.0)   // #A58BFF
    static let sakura = Color(red: 1.0, green: 0.722, blue: 0.824)      // #FFB8D2
    static let lavender = Color(red: 0.812, green: 0.765, blue: 1.0)    // #CFC3FF
    static let sky = Color(red: 0.749, green: 0.878, blue: 1.0)         // #BFE0FF

    // Flat on purpose: no gradients anywhere (Kevyn found them tacky).

    /// Neutral glass: nothing laid over it.
    static let glassWash = Color.clear

    /// A card's tint: none at rest, a flat, quiet lavender when chosen.
    static func cardWash(selected: Bool, dark: Bool = true) -> Color {
        selected ? lavender.opacity(dark ? 0.16 : 0.22) : .clear
    }

    /// A card's hairline edge.
    static func rim(dark: Bool) -> Color {
        Color.white.opacity(dark ? 0.12 : 0.7)
    }

    static let matcha = Color(red: 0.776, green: 0.918, blue: 0.769)    // #C6EAC4
    static let lemon = Color(red: 1.0, green: 0.906, blue: 0.639)       // #FFE7A3
    static let peach = Color(red: 1.0, green: 0.808, blue: 0.690)       // #FFCEB0

    /// The six pastels an icon tile can wear, each with a deeper ink for its glyph.
    static let tiles: [(fill: Color, ink: Color)] = [
        (lavender, Color(red: 0.42, green: 0.30, blue: 0.86)),
        (sakura, Color(red: 0.80, green: 0.25, blue: 0.48)),
        (sky, Color(red: 0.16, green: 0.45, blue: 0.80)),
        (matcha, Color(red: 0.20, green: 0.52, blue: 0.25)),
        (lemon, Color(red: 0.62, green: 0.45, blue: 0.02)),
        (peach, Color(red: 0.80, green: 0.38, blue: 0.16)),
    ]

    /// A stable pastel for a symbol or title, so the same tool keeps its color everywhere.
    static func tile(for key: String) -> (fill: Color, ink: Color) {
        let sum = key.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return tiles[sum % tiles.count]
    }

    /// The action purple as a lit gradient, for chosen controls on the island.
    static let actionFill = action

    /// Progress bars: sakura into lavender.
    static let meterFill = lavender

    /// Rounded type, as in the Mochi mockup.
    static func rounded(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        .system(style).weight(weight) // Mochi: SF Pro like the system, not SF Rounded
    }
}

/// Fork (Mochi): a pastel icon tile, used by Settings rows, the sidebar and page headers.
struct MochiIconTile: View {
    let symbol: String
    var size: CGFloat = 26
    var colorKey: String? = nil
    /// The island is always dark, whatever the system appearance.
    var forceDark = false
    @Environment(\.colorScheme) private var colorScheme

    // Fork (Mochi): System Settings style. A solid system color square with
    // a white SF Symbol, the same in light and dark, no outline.
    static let solids: [Color] = [
        Color(nsColor: .systemPurple), Color(nsColor: .systemPink), Color(nsColor: .systemBlue),
        Color(nsColor: .systemGreen), Color(nsColor: .systemOrange), Color(nsColor: .systemTeal),
        Color(nsColor: .systemIndigo), Color(nsColor: .systemRed),
    ]

    var body: some View {
        let key = colorKey ?? symbol
        let sum = key.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .medium))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .fill(Self.solids[sum % Self.solids.count])
            )
    }
}

