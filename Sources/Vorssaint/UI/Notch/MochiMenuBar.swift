// SPDX-License-Identifier: GPL-3.0-or-later
// Fork (Mochi): the island's content as a menu bar item, for the
// "Barra de menus" style. Live activity text beside a Mochi glyph, and a
// popover with the island's main tabs.

import AppKit
import Combine
import SwiftUI

final class MochiMenuBarController: NSObject, NSPopoverDelegate {
    static let shared = MochiMenuBarController()

    private var item: NSStatusItem?
    private var popover: NSPopover?
    private var bag = Set<AnyCancellable>()
    private var clock: Timer?
    private var noticeText: String?
    private var noticeWork: DispatchWorkItem?
    private var knownNotifications = Set<UUID>()
    private var unread = false
    let model = MochiMenuBarModel()

    func sync() {
        let wanted = MochiBarStyle.isMenuBar && AppFeature.notch.isAvailable
        wanted ? install() : uninstall()
    }

    private func install() {
        guard item == nil else { refresh(); return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "MochiBarraDeMenus"
        if let button = item.button {
            button.image = Self.glyph
            button.imagePosition = .imageRight
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.item = item
        knownNotifications = Set(NotchNotificationService.shared.items.map(\.id))

        let changes: [AnyPublisher<Void, Never>] = [
            NotchMusicService.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            NotchCallService.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            NotchTimerService.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            NotchDownloadService.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(changes)
            .debounce(for: .milliseconds(120), scheduler: RunLoop.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &bag)
        NotchNotificationService.shared.objectWillChange
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .sink { [weak self] in self?.notificationsChanged() }
            .store(in: &bag)
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        refresh()
    }

    private func uninstall() {
        bag.removeAll()
        clock?.invalidate(); clock = nil
        popover?.performClose(nil); popover = nil
        if let item { NSStatusBar.system.removeStatusItem(item) }
        item = nil
    }

    // MARK: - Live text

    private func tick() {
        // Only the clocks need a per-second refresh.
        if NotchCallService.shared.call != nil || NotchTimerService.shared.session.hasSession { refresh() }
    }

    private func notificationsChanged() {
        let items = NotchNotificationService.shared.items
        let fresh = items.filter { !knownNotifications.contains($0.id) }
        knownNotifications = Set(items.map(\.id))
        if items.isEmpty { unread = false }
        if let newest = fresh.max(by: { $0.received < $1.received }), popover?.isShown != true {
            let c = newest.content
            let detail = c.compactDetail
            flash(detail.isEmpty ? c.compactTitle : "\(c.compactTitle): \(detail)")
            unread = true
        }
        refresh()
    }

    private func flash(_ text: String) {
        noticeText = text
        noticeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.noticeText = nil; self?.refresh() }
        noticeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    private func refresh() {
        guard let button = item?.button else { return }
        let title = NSMutableAttributedString()
        let font = NSFont.menuBarFont(ofSize: 0)
        func add(_ s: String, _ color: NSColor? = nil, mono: Bool = false) {
            var attrs: [NSAttributedString.Key: Any] = [.font: mono ? NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular) : font]
            if let color { attrs[.foregroundColor] = color }
            title.append(NSAttributedString(string: s, attributes: attrs))
        }
        if let noticeText {
            add(Self.clip(noticeText, 46))
        } else if let call = NotchCallService.shared.call {
            add("● ", .systemGreen)
            add("\(call.name) ")
            add(Self.clock(Date().timeIntervalSince(call.start)), mono: true)
            if NotchCallService.shared.muted { add("  mudo", .secondaryLabelColor) }
        } else if NotchTimerService.shared.session.hasSession {
            let s = NotchTimerService.shared.session
            add(s.isPaused ? "⏸ " : "⏱ ")
            add(Self.clock(s.reading(at: NotchTimerService.shared.now)), mono: true)
        } else if let d = NotchDownloadService.shared.items.first(where: { $0.active && !$0.completed }) {
            add("↓ ")
            add(d.fraction.map { "\(Int($0 * 100))%" } ?? Self.clip(d.name, 18), mono: true)
        } else if let p = NotchMusicService.shared.playback, p.isPlaying {
            let parts = [p.track.title, p.track.artist].compactMap { $0 }.filter { !$0.isEmpty }
            if !parts.isEmpty { add("♪ " + Self.clip(parts.joined(separator: " · "), 30)) }
        }
        if unread && noticeText == nil {
            add(title.length > 0 ? "  ●" : "●", .systemOrange)
        }
        if title.length > 0 { add(" ") }
        button.attributedTitle = title
        button.imagePosition = title.length > 0 ? .imageRight : .imageOnly
    }

    // MARK: - Popover

    @objc private func clicked() {
        if let popover, popover.isShown { popover.performClose(nil); return }
        guard let button = item?.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            for style in MochiBarStyle.allCases {
                let entry = NSMenuItem(title: "Estilo: \(style.label)", action: #selector(pickStyle(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = style.rawValue
                entry.state = MochiBarStyle.current == style ? .on : .off
                menu.addItem(entry)
            }
            item?.menu = menu
            button.performClick(nil)
            item?.menu = nil
            return
        }
        let unreadBefore = unread
        unread = false
        noticeText = nil
        refresh()
        model.tab = unreadBefore ? .notifications
            : (NotchMusicService.shared.playback?.isPlaying == true ? .music : model.tab)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: MochiMenuBarView(model: model) { [weak self] in
            self?.popover?.performClose(nil)
        })
        self.popover = popover
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    /// Fork (Mochi): the main status icon opens this popover too.
    func showPopover(from button: NSStatusBarButton) {
        if let popover, popover.isShown { popover.performClose(nil); return }
        let unreadBefore = unread
        unread = false
        noticeText = nil
        if item != nil { refresh() }
        model.tab = unreadBefore ? .notifications
            : (NotchMusicService.shared.playback != nil ? .music : model.tab)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: MochiMenuBarView(model: model) { [weak self] in
            self?.popover?.performClose(nil)
        })
        self.popover = popover
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    @objc private func pickStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let style = MochiBarStyle(rawValue: raw) else { return }
        MochiBarStyle.apply(style)
    }

    func popoverDidClose(_ notification: Notification) { popover = nil }

    // MARK: - Helpers

    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func clip(_ s: String, _ n: Int) -> String {
        let flat = s.replacingOccurrences(of: "\n", with: " ")
        return flat.count > n ? String(flat.prefix(n - 1)) + "…" : flat
    }

    /// The Mochi blob with two eyes, as a template so it follows the bar.
    static let glyph: NSImage = {
        let image = NSImage(size: NSSize(width: 19, height: 16), flipped: true) { _ in
            let body = NSBezierPath()
            body.move(to: NSPoint(x: 5, y: 1.5))
            body.line(to: NSPoint(x: 14, y: 1.5))
            body.curve(to: NSPoint(x: 18.5, y: 8.4), controlPoint1: NSPoint(x: 17, y: 1.5), controlPoint2: NSPoint(x: 18.5, y: 4.4))
            body.curve(to: NSPoint(x: 9.5, y: 15), controlPoint1: NSPoint(x: 18.5, y: 12.9), controlPoint2: NSPoint(x: 14.8, y: 15))
            body.curve(to: NSPoint(x: 0.5, y: 8.4), controlPoint1: NSPoint(x: 4.2, y: 15), controlPoint2: NSPoint(x: 0.5, y: 12.9))
            body.curve(to: NSPoint(x: 5, y: 1.5), controlPoint1: NSPoint(x: 0.5, y: 4.4), controlPoint2: NSPoint(x: 2, y: 1.5))
            body.close()
            body.append(NSBezierPath(ovalIn: NSRect(x: 6.2, y: 6.6, width: 2.2, height: 3.4)))
            body.append(NSBezierPath(ovalIn: NSRect(x: 10.6, y: 6.6, width: 2.2, height: 3.4)))
            body.windingRule = .evenOdd
            NSColor.black.setFill()
            body.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Mochi"
        return image
    }()
}

// MARK: - Popover content

final class MochiMenuBarModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case music, notifications, clipboard, tools
        var id: String { rawValue }
        var label: String {
            switch self {
            case .notifications: return "Avisos"
            case .music: return "Música"
            case .clipboard: return "Clipboard"
            case .tools: return "Ferramentas"
            }
        }
        var symbol: String {
            switch self {
            case .notifications: return "bell.fill"
            case .music: return "music.note"
            case .clipboard: return "doc.on.clipboard.fill"
            case .tools: return "sun.max.fill"
            }
        }
    }
    @Published var tab: Tab = .music
}

struct MochiMenuBarView: View {
    @ObservedObject var model: MochiMenuBarModel
    let close: () -> Void
    @ObservedObject private var notifications = NotchNotificationService.shared
    @ObservedObject private var music = NotchMusicService.shared
    @ObservedObject private var calls = NotchCallService.shared
    @ObservedObject private var timer = NotchTimerService.shared
    @ObservedObject private var clipboard = ClipboardHistoryService.shared
    @ObservedObject private var recorder = ScreenRecorderService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let call = calls.call { callCard(call) }
            if timer.session.hasSession { timerCard }
            Picker("", selection: $model.tab) {
                ForEach(MochiMenuBarModel.Tab.allCases) { tab in
                    Label(tab.label, systemImage: tab.symbol).tag(tab)
                }
            }
            .pickerStyle(.segmented).labelsHidden()
            Group {
                switch model.tab {
                case .notifications: notificationsPage
                case .music: musicPage
                case .clipboard: clipboardPage
                case .tools: toolsPage
                }
            }
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .top)
            Divider()
            HStack {
                Button("Ajustes do Mochi") {
                    close()
                    SettingsRouter.shared.page = .notch
                    (NSApp.delegate as? AppDelegate)?.openSettingsWindow()
                }
                Spacer()
                Button("Sair") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless).font(.callout).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(width: 380)
    }

    // MARK: Cards

    private func callCard(_ call: NotchCall) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "phone.fill").foregroundStyle(.white)
                .frame(width: 30, height: 30).background(Circle().fill(Color.green))
            VStack(alignment: .leading, spacing: 1) {
                Text(call.name).font(.headline)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(MochiMenuBarController.clock(ctx.date.timeIntervalSince(call.start)))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Spacer()
            roundButton(calls.muted ? "mic.slash.fill" : "mic.fill") { calls.toggleMute() }
            if calls.canHangUp {
                roundButton("phone.down.fill", tint: .red) { calls.hangUp() }
            }
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 14).fill(.quaternary))
    }

    private var timerCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "timer").font(.title3).frame(width: 30, height: 30)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(MochiMenuBarController.clock(timer.session.reading(at: timer.now)))
                    .font(.title2.monospacedDigit().weight(.medium))
            }
            Spacer()
            roundButton(timer.session.isPaused ? "play.fill" : "pause.fill") { timer.pauseOrResume() }
            roundButton("xmark", tint: .red) { timer.cancel() }
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 14).fill(.quaternary))
    }

    private func roundButton(_ symbol: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint == nil ? Color.primary : Color.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(tint ?? Color.primary.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }

    // MARK: Pages

    private var notificationsPage: some View {
        VStack(alignment: .leading, spacing: 6) {
            let items = notifications.items.sorted { $0.received > $1.received }
            if items.isEmpty {
                empty("Nenhum aviso", "bell.slash")
            } else {
                HStack {
                    Text("Notificações").font(.headline)
                    Spacer()
                    Button("Limpar") { notifications.clearAll() }.buttonStyle(.borderless).font(.callout)
                }
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(items.prefix(20)) { item in notificationRow(item) }
                    }
                }
                .frame(maxHeight: 360)
            }
        }
    }

    private func notificationRow(_ item: NotchSystemNotification) -> some View {
        let c = item.content
        return HStack(alignment: .top, spacing: 10) {
            NotchNotificationAppIcon(app: c.app, title: c.title, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(c.compactTitle).font(.callout.weight(.semibold)).lineLimit(1)
                    Spacer()
                    Text(item.received, style: .relative).font(.caption2).foregroundStyle(.tertiary)
                }
                if !c.compactDetail.isEmpty {
                    Text(c.compactDetail).font(.callout).foregroundStyle(.secondary).lineLimit(4)
                }
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 12).fill(.quaternary))
        .contentShape(Rectangle())
        .onTapGesture {
            guard item.canOpen else { return }
            close()
            notifications.open(item.id) { _ in }
        }
        .contextMenu { Button("Apagar") { notifications.dismiss(item.id) } }
    }

    private var musicPage: some View {
        Group {
            if let p = music.playback {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Group {
                            if let art = music.artwork { Image(nsImage: art).resizable().aspectRatio(contentMode: .fill) }
                            else { Image(systemName: "music.note").font(.title).foregroundStyle(.secondary) }
                        }
                        .frame(width: 64, height: 64)
                        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.track.title ?? "Sem título").font(.headline).lineLimit(2)
                            Text(p.track.artist ?? "").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 30) {
                        musicButton("backward.fill") { music.send(.previous) }
                        musicButton(p.isPlaying ? "pause.fill" : "play.fill", size: 22) { music.send(.toggle) }
                        musicButton("forward.fill") { music.send(.next) }
                    }
                }
            } else {
                empty("Nada tocando", "music.note")
            }
        }
    }

    private func musicButton(_ symbol: String, size: CGFloat = 17, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).frame(width: 40, height: 40).contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private var clipboardPage: some View {
        VStack(alignment: .leading, spacing: 2) {
            let entries = Array(clipboard.entries.prefix(10))
            if entries.isEmpty {
                empty("Histórico vazio", "doc.on.clipboard")
            } else {
                ForEach(entries, id: \.id) { entry in
                    Button {
                        clipboard.copy(entry) { _ in }
                        close()
                    } label: {
                        HStack {
                            Text(entry.text.isEmpty ? (entry.filePaths.first.map { ($0 as NSString).lastPathComponent } ?? "Imagem") : MochiMenuBarController.clip(entry.text, 60))
                                .lineLimit(1)
                            Spacer()
                            Text(entry.copiedAt, style: .relative).font(.caption2).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(MochiRowButtonStyle())
                }
            }
        }
    }

    private var toolsPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                toolTile("Print", "camera.viewfinder") {
                    close()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { ScreenshotService.shared.capture() }
                }
                toolTile(recorder.isRecording ? "Parar" : "Gravar", recorder.isRecording ? "stop.circle.fill" : "record.circle") {
                    close()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { ScreenRecorderService.shared.toggle() }
                }
                toolTile("Texto da tela", "text.viewfinder") {
                    close()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { ScreenTextService.shared.capture() }
                }
                toolTile("Comandos", "command") {
                    close()
                    CommandBarService.shared.show()
                }
            }
            if AppFeature.brightness.isAvailable {
                BrightnessSection(collapsible: false)
            }
        }
    }

    private func toolTile(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium))
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color.accentColor.opacity(0.18)))
                    .foregroundStyle(Color.accentColor)
                Text(title).font(.caption).foregroundStyle(.primary).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14).fill(.quaternary))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private func empty(_ text: String, _ symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tertiary)
            Text(text).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 110)
    }
}

private struct MochiRowButtonStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(hovering ? Color.white : Color.primary)
            .background(RoundedRectangle(cornerRadius: 7).fill(hovering ? Color.accentColor : Color.clear))
            .onHover { hovering = $0 }
    }
}
