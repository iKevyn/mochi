// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Fork (Mochi): the open island's top row as a compact segmented pill bar,
/// like macOS 26's segmented controls. A few everyday pages are one click
/// away; "Mais" opens the sections gallery for the rest. The bar never grows
/// past its side of the row: it drops the active label, then collapses to the
/// plain sections button.
struct NotchTabPills: View {
    @ObservedObject var service: NotchService
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection

    static let height: CGFloat = NotchTabPillsSupport.barHeight

    private var tabs: [NotchModule] {
        NotchTabPillsSupport.tabs().filter { service.modules.contains($0) }
    }

    /// The page shown when it is not a pinned tab: "Mais" takes its icon and name.
    private var other: NotchModule? {
        service.showingSections || tabs.contains(service.selected) ? nil : service.selected
    }

    private var moreOn: Bool { service.showingSections || other != nil }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(labels: true)
            bar(labels: false)
            NotchSectionsButton(action: service.toggleSections)
        }
        .frame(height: Self.height)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.86), value: service.selected)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.86), value: service.showingSections)
    }

    private func bar(labels: Bool) -> some View {
        HStack(spacing: 1) {
            ForEach(tabs) { module in
                pill(symbol: module == .hub ? "cloud.sun.fill" : module.symbol,
                     title: module == .hub ? (l10n.language == .ptBR ? "Tempo" : "Weather") : module.title(l10n.language),
                     on: !service.showingSections && service.selected == module, labels: labels) {
                    service.select(module)
                }
            }
            let otherTitle = other?.title(l10n.language)
            pill(symbol: other?.symbol ?? "ellipsis",
                 title: otherTitle ?? (l10n.language == .ptBR ? "Mais" : "More"),
                 on: moreOn, labels: labels, action: service.toggleSections)
        }
        .padding(2)
        .background(.white.opacity(0.08), in: Capsule())
        .fixedSize()
    }

    private func pill(symbol: String, title: String, on: Bool, labels: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(width: 14)
                if on && labels {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .transition(.opacity)
                }
            }
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.6))
            .padding(.horizontal, on && labels ? 10 : 6)
            .frame(height: Self.height - 4)
            .frame(minWidth: Self.height - 4)
            .background {
                if on {
                    Capsule().fill(.white)
                        .matchedGeometryEffect(id: "pill", in: selection)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
