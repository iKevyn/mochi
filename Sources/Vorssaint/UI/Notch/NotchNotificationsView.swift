// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct NotchNotificationsView: View {
    let size: CGSize
    @ObservedObject private var service = NotchNotificationService.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var l10n = L10n.shared
    private var text: NotchNotificationStrings { FeatureStrings.notchNotifications(l10n.language) }

    var body: some View {
        Group {
            if !permissions.accessibility {
                VStack(alignment: .leading, spacing: 10) {
                    PermissionRow(kind: .accessibility)
                    Text(text.privacy).font(.callout).foregroundStyle(.white.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if service.items.isEmpty {
                HStack(spacing: 14) {
                    Image(systemName: "bell").font(.system(size: 26, weight: .light)).foregroundStyle(.white.opacity(0.6))
                        .frame(width: 56, height: 56)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(service.monitoring ? text.empty : text.waiting).font(.headline)
                        Text(text.privacy).font(.caption).foregroundStyle(.white.opacity(0.65))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Fork (Mochi): a vertical stack of bubbles that shrink and
                // fade at the edges as they scroll, like iOS's notification list.
                ScrollView(.vertical) {
                    LazyVStack(spacing: 8) {
                        ForEach(service.items) { item in
                            NotchNotificationBubble(item: item, service: service, text: text)
                                .scrollTransition(.interactive, axis: .vertical) { content, phase in
                                    content
                                        .scaleEffect(phase.isIdentity ? 1 : 0.86, anchor: phase.value < 0 ? .bottom : .top)
                                        .opacity(phase.isIdentity ? 1 : 0.25)
                                        .blur(radius: phase.isIdentity ? 0 : 2)
                                        .offset(y: phase.isIdentity ? 0 : phase.value * -10)
                                }
                        }
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, max(0, (size.width - 420) / 2))
                }
                .scrollIndicators(.never)
                .scrollClipDisabled(false)
                .animation(.spring(response: 0.36, dampingFraction: 0.78), value: service.items.map(\.id))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.locale, l10n.language.formattingLocale())
    }
}

/// The page shows only the cards, so clearing sits in the island's header
/// like the captures page's. Observes the inbox on its own, so a new message
/// does not redraw the island.
struct NotchClearNotificationsButton: View {
    @ObservedObject private var notifications = NotchNotificationService.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        NotchIconButton(symbol: "trash", title: FeatureStrings.notchNotifications(l10n.language).clearAll,
                        action: Self.confirmClearAboveIsland)
            .disabled(notifications.items.isEmpty || notifications.openingID != nil)
    }

    /// With the system banner dismissed, a banner shown while the island was
    /// closed may never reach Notification Center before macOS 27, so the
    /// island can hold the only copy. Clearing asks first, above the island.
    static func confirmClearAboveIsland() {
        DispatchQueue.main.async {
            let l10n = L10n.shared
            let title = FeatureStrings.notchNotifications(l10n.language).clearAll
            guard NSAlert.confirmAboveIsland(title, message: "", action: title, destructive: true,
                                             cancel: l10n.s.uninstallerCancel) else { return }
            NotchNotificationService.shared.clearAll()
        }
    }
}

/// One card per message: its app and actions on top, the text below taking
/// whatever room the card has.
private struct NotchNotificationRow: View {
    let item: NotchSystemNotification
    @ObservedObject var service: NotchNotificationService
    let text: NotchNotificationStrings
    @State private var feedback: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                NotchNotificationAppIcon(app: item.content.app, title: item.content.title, size: 18)
                Text(item.content.app.isEmpty ? text.title : item.content.app)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(item.received, format: .dateTime.hour().minute()).monospacedDigit()
                if service.openingID == item.id {
                    ProgressView().controlSize(.mini)
                } else if service.canOpen(item) {
                    NotchIconButton(symbol: "arrow.up.forward.app", title: text.open) {
                        feedback = nil
                        service.open(item.id) { result in
                            if result == .unavailable || result == .uncertain { feedback = text.unavailable }
                        }
                    }
                    .disabled(service.openingID != nil)
                }
                NotchIconButton(symbol: "xmark", title: text.dismiss) { service.dismiss(item.id) }
                    .disabled(service.openingID == item.id)
            }
            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
            .frame(height: 22)
            Text(item.content.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
            if !item.content.subtitle.isEmpty { Text(item.content.subtitle).font(.system(size: 12)).lineLimit(1) }
            if !item.content.body.isEmpty {
                Text(item.content.body).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if let message = feedback ?? (service.unavailableID == item.id ? text.unavailable : nil) {
                Text(message).font(.caption).foregroundStyle(.orange).lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        .clipped()
        .accessibilityElement(children: .contain)
    }
}

/// Fork (Mochi): one notification as a soft glass bubble: the app's icon,
/// who or what it is, two lines of text. Open and dismiss show on hover.
private struct NotchNotificationBubble: View {
    let item: NotchSystemNotification
    @ObservedObject var service: NotchNotificationService
    let text: NotchNotificationStrings
    @State private var hovered = false
    @State private var feedback: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        HStack(alignment: .top, spacing: 11) {
            NotchNotificationAppIcon(app: item.content.app, title: item.content.title, size: 34)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.content.title.isEmpty ? (item.content.app.isEmpty ? text.title : item.content.app)
                         : item.content.title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if hovered {
                        actions.transition(.opacity.combined(with: .scale(scale: 0.8)))
                    } else {
                        Text(item.received, format: .dateTime.hour().minute())
                            .font(.system(size: 11, design: .rounded)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .frame(height: 18)
                let line = [item.content.subtitle, item.content.body].filter { !$0.isEmpty }.joined(separator: " · ")
                if !line.isEmpty {
                    Text(line)
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !item.content.app.isEmpty, !item.content.title.isEmpty {
                    Text(item.content.app)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(Mochi.lavender.opacity(0.75))
                        .lineLimit(1)
                }
                if let message = feedback ?? (service.unavailableID == item.id ? text.unavailable : nil) {
                    Text(message).font(.caption).foregroundStyle(.orange).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(hovered ? 0.10 : 0.06), in: shape)
        .background(Mochi.cardWash(selected: hovered), in: shape)
        .overlay(shape.strokeBorder(Mochi.rim(dark: true).opacity(0.6), lineWidth: 0.6))
        .contentShape(shape)
        .onTapGesture {
            guard service.canOpen(item), service.openingID == nil else { return }
            feedback = nil
            service.open(item.id) { result in
                if result == .unavailable || result == .uncertain { feedback = text.unavailable }
            }
        }
        .onHover { over in withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { hovered = over } }
        .transition(.asymmetric(insertion: .scale(scale: 0.9).combined(with: .opacity),
                                removal: .move(edge: .trailing).combined(with: .opacity)))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 2) {
            if service.openingID == item.id {
                ProgressView().controlSize(.mini)
            } else if service.canOpen(item) {
                NotchIconButton(symbol: "arrow.up.forward.app", title: text.open) {
                    feedback = nil
                    service.open(item.id) { result in
                        if result == .unavailable || result == .uncertain { feedback = text.unavailable }
                    }
                }
                .disabled(service.openingID != nil)
            }
            NotchIconButton(symbol: "xmark", title: text.dismiss) { service.dismiss(item.id) }
                .disabled(service.openingID == item.id)
        }
        .frame(height: 18)
    }
}

/// A banner held open under the pointer: the whole message with its actions,
/// laid out with the fonts and limits the service measured it with.
struct NotchNotificationPreviewView: View {
    let notice: NotchNotice
    let content: NotchNotificationContent
    @ObservedObject var service: NotchService
    @ObservedObject private var notifications = NotchNotificationService.shared
    @ObservedObject private var l10n = L10n.shared
    private var text: NotchNotificationStrings { FeatureStrings.notchNotifications(l10n.language) }
    private var item: NotchSystemNotification? {
        notifications.items.first { $0.id == notice.notificationID }
    }

    @State private var hovering = false
    private typealias Layout = NotchNotificationPreviewLayout

    private var canOpen: Bool { item.map { notifications.canOpen($0) } ?? false }

    var body: some View {
        HStack(alignment: .top, spacing: Layout.iconGap) {
            NotchNotificationAppIcon(app: content.app, title: content.title, size: Layout.iconSize)
            VStack(alignment: .leading, spacing: Layout.spacing) {
                header
                if !content.subtitle.isEmpty {
                    Text(content.subtitle)
                        .font(Font(Layout.subtitleFont as CTFont))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(Layout.subtitleLines)
                }
                if !content.body.isEmpty {
                    Text(content.body)
                        .font(Font(Layout.bodyFont as CTFont))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(Layout.bodyLines)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .onTapGesture { if canOpen, notifications.openingID == nil { service.activateNotice(notice) } }
        .onHover { hovering = $0 }
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(notice.accessibilityText)
        .accessibilityAddTraits(canOpen ? .isButton : [])
        .environment(\.locale, l10n.language.formattingLocale())
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(content.title.isEmpty ? (content.app.isEmpty ? text.title : content.app) : content.title)
                .font(Font(Layout.titleFont as CTFont))
                .lineLimit(Layout.titleLines)
                .layoutPriority(1)
            Spacer(minLength: 4)
            // Fork (Mochi) 26/11: sem o contador da caixa de entrada, só a hora.
            if false, notifications.items.count > 1 {
                Button { service.open(.notifications) } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "tray.full").font(.system(size: 9.5, weight: .semibold))
                        Text(notifications.items.count, format: .number)
                            .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                    }
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 6)
                    .frame(height: 16)
                    .background(.white.opacity(0.1), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(text.title)
                .accessibilityLabel(text.title)
                .accessibilityValue(Text(notifications.items.count, format: .number))
            }
            if notifications.openingID == notice.notificationID {
                ProgressView().controlSize(.mini)
            } else if let item {
                Text(item.received, format: .dateTime.hour().minute())
                    .font(.system(size: 11)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.45))
            }
            Button { service.dismissNotification(notice) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 16, height: 16)
                    .background(.white.opacity(0.12), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0)
            .help(text.dismiss)
            .accessibilityLabel(text.dismiss)
        }
        .frame(height: Layout.headerHeight)
    }
}

struct NotchNotificationAppIcon: View {
    let app: String
    var title: String = ""
    let size: CGFloat
    @ObservedObject private var service = NotchNotificationService.shared
    // Fork (Mochi): chat photo / album cover in place of the app icon.
    @ObservedObject private var avatars = MochiNotificationAvatars.shared
    @ObservedObject private var music = NotchMusicService.shared

    var body: some View {
        if let picture = avatars.image(app: app, title: title) {
            let isMusic = MochiNotificationAvatars.musicApps.contains(app)
            Image(nsImage: picture).resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(isMusic ? AnyShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)) : AnyShape(Circle()))
                .overlay(alignment: .bottomTrailing) {
                    if size >= 24, let icon = service.icon(for: app) {
                        Image(nsImage: icon).resizable().scaledToFit()
                            .frame(width: size * 0.44, height: size * 0.44)
                            .offset(x: size * 0.08, y: size * 0.08)
                    }
                }
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            appIcon
        }
    }

    private var appIcon: some View {
        Group {
            if let icon = service.icon(for: app) {
                Image(nsImage: icon).resizable().scaledToFit()
            } else {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: size * 0.48, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: size, height: size)
                    .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: size * 0.24))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
