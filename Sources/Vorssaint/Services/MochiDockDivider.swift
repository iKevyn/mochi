// SPDX-License-Identifier: GPL-3.0-or-later
// Fork (Mochi): a Dock divider that looks like the system's own (the line
// before Downloads). macOS has no way to add one: a fake app gets boxed in
// a white tile on macOS 26+. So the Dock gets a native spacer tile
// (`small-spacer-tile`) and Mochi draws the system-looking line over each
// spacer, sized like the real separator. Positions are read through
// Accessibility (Mochi already has it) every second.
// Off: defaults write com.vorssaint.utils.dev forkDockDivider -bool false
// Debug: defaults write com.vorssaint.utils.dev forkDockDividerDebug -bool true → /tmp/mochi-dock.log

import AppKit
import ApplicationServices
import SwiftUI
import ScreenCaptureKit

final class MochiDockDivider {
    static let shared = MochiDockDivider()

    private var timer: Timer?
    private var panels: [NSPanel] = []
    private var loggedOnce = false
    private var shotObserver: NSObjectProtocol?
    private var lastSeparator: CGRect?
    private var lastSpacer: CGRect?
    private var tick = 0
    let style = DockDividerStyle()

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: "forkDockDivider") as? Bool ?? true
    }

    func start() {
        guard Self.enabled, timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        // Debug: `dev.kevyn.mochi.dockShot` saves the real separator and our line
        // to /tmp/mochi-dock-sep.png and /tmp/mochi-dock-spacer.png (2x pixels).
        shotObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("dev.kevyn.mochi.dockShot"), object: nil, queue: .main) { [weak self] _ in
            self?.shoot()
        }
        refresh()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }

    private struct Item { let subrole: String; let title: String; let frame: CGRect }

    private func items() -> [Item] {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return [] }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
            var value: AnyObject?
            AXUIElementCopyAttributeValue(e, a as CFString, &value)
            return value
        }
        var result: [Item] = []
        for list in (attr(app, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
            for item in (attr(list, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
                var origin = CGPoint.zero, size = CGSize.zero
                if let v = attr(item, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &origin) }
                if let v = attr(item, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &size) }
                result.append(Item(subrole: attr(item, kAXSubroleAttribute) as? String ?? "",
                                   title: attr(item, kAXTitleAttribute) as? String ?? "",
                                   frame: CGRect(origin: origin, size: size)))
            }
        }
        return result
    }

    private func refresh() {
        let all = items()
        if UserDefaults.standard.bool(forKey: "forkDockDividerDebug"), !loggedOnce, !all.isEmpty {
            loggedOnce = true
            let text = all.map { "\($0.subrole) | \($0.title) | \($0.frame)" }.joined(separator: "\n")
            try? text.write(toFile: "/tmp/mochi-dock.log", atomically: true, encoding: .utf8)
        }
        // Spacer tiles: Dock items with no title that are not the system separator.
        let spacers = all.filter {
            $0.subrole.localizedCaseInsensitiveContains("spacer")
                || ($0.title.isEmpty && $0.subrole != "AXSeparatorDockItem" && $0.frame.width > 0)
        }
        let separator = all.first { $0.subrole == "AXSeparatorDockItem" }
        let visible = all.contains { $0.frame.width > 0 } && dockOnScreen(all)
        let frames = visible ? spacers.map(\.frame) : []
        lastSeparator = separator?.frame
        lastSpacer = spacers.first?.frame
        style.reload()
        tick += 1
        if tick % 4 == 1, let spacer = lastSpacer { sampleBackground(beside: spacer) }
        while panels.count < frames.count { panels.append(makePanel()) }
        while panels.count > frames.count { panels.removeLast().orderOut(nil) }
        guard let primary = NSScreen.screens.first else { return }
        for (panel, ax) in zip(panels, frames) {
            // Calibrated against the real separator (see shoot()).
            let height = style.height
            let width: CGFloat = 8
            let cocoaY = primary.frame.maxY - ax.maxY + (ax.height - height) / 2 - style.offsetY
            let frame = CGRect(x: ax.midX - width / 2, y: cocoaY, width: width, height: height)
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            if !panel.isVisible { panel.orderFrontRegardless() }
        }
    }

    /// An auto-hidden Dock moves its items off the screen's edge.
    private func dockOnScreen(_ all: [Item]) -> Bool {
        guard let primary = NSScreen.screens.first, let item = all.first(where: { $0.frame.width > 0 }) else { return false }
        return item.frame.maxY <= primary.frame.height + 1 && item.frame.minY >= 0
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.contentView = NSHostingView(rootView: DockDividerLine(style: style))
        return panel
    }
}

/// Line look, tunable live with defaults (forkDockLine*), calibrated
/// against the real separator's pixels.
final class DockDividerStyle: ObservableObject {
    @Published var white: Double = 1
    @Published var alpha: Double = 0.32
    @Published var width: Double = 1
    @Published var height: CGFloat = 48
    @Published var offsetY: CGFloat = 0
    /// Dock glass colour right beside the line (sRGB 0...1), sampled.
    @Published var background: (Double, Double, Double)?
    /// The system line brightens what is behind it by about the same amount
    /// in every channel (plus-lighter): 0.21 measured on 2026-11-20.
    var add: Double { UserDefaults.standard.object(forKey: "forkDockLineAdd") as? Double ?? 0.21 }

    var color: Color {
        if let bg = background {
            // Per channel: capture (display space) vs drawing (sRGB) shift green
            // the most; values matched against the real line's pixels.
            let d = UserDefaults.standard
            func k(_ key: String, _ v: Double) -> Double { d.object(forKey: key) as? Double ?? v }
            return Color(.sRGB, red: min(1, bg.0 + k("forkDockLineAddR", add + 0.016)),
                         green: min(1, bg.1 + k("forkDockLineAddG", 0.265)),
                         blue: min(1, bg.2 + k("forkDockLineAddB", 0.195)))
        }
        return Color(white: white).opacity(alpha)
    }

    func reload() {
        let d = UserDefaults.standard
        func num(_ k: String, _ fallback: Double) -> Double { d.object(forKey: k) as? Double ?? fallback }
        let next = (num("forkDockLineWhite", 1), num("forkDockLineAlpha", 0.32), num("forkDockLineWidth", 1.1),
                    num("forkDockLineHeight", 57.5), num("forkDockLineOffsetY", -2.25))
        if white != next.0 { white = next.0 }
        if alpha != next.1 { alpha = next.1 }
        if width != next.2 { width = next.2 }
        if height != CGFloat(next.3) { height = CGFloat(next.3) }
        if offsetY != CGFloat(next.4) { offsetY = CGFloat(next.4) }
    }
}

extension MochiDockDivider {
    /// Averages a thin column of the Dock glass left of the line.
    func sampleBackground(beside spacer: CGRect) {
        let rect = CGRect(x: spacer.minX + 4, y: spacer.minY + 16, width: 4, height: max(8, spacer.height - 40))
        let style = self.style
        Task {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                  let display = content.displays.first else { return }
            let config = SCStreamConfiguration()
            config.sourceRect = rect
            config.width = Int(rect.width)
            config.height = Int(rect.height)
            config.showsCursor = false
            guard let image = try? await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: config) else { return }
            let rep = NSBitmapImageRep(cgImage: image)
            var r = 0.0, g = 0.0, b = 0.0, n = 0.0
            for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                r += c.redComponent; g += c.greenComponent; b += c.blueComponent; n += 1
            } }
            guard n > 0 else { return }
            let next = (r / n, g / n, b / n)
            await MainActor.run {
                if let old = style.background, abs(old.0 - next.0) + abs(old.1 - next.1) + abs(old.2 - next.2) < 0.01 { return }
                style.background = next
            }
        }
    }

    func shoot() {
        guard let sep = lastSeparator, let spacer = lastSpacer else { return }
        Task {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                  let display = content.displays.first else { return }
            for (rect, name) in [(sep, "sep"), (spacer, "spacer")] {
                let filter = SCContentFilter(display: display, excludingWindows: [])
                let config = SCStreamConfiguration()
                config.sourceRect = rect
                config.width = Int(rect.width * 2)
                config.height = Int(rect.height * 2)
                config.showsCursor = false
                guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                else { continue }
                let rep = NSBitmapImageRep(cgImage: image)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: "/tmp/mochi-dock-\(name).png"))
            }
        }
    }
}

/// The system separator: a hairline, rounded.
private struct DockDividerLine: View {
    @ObservedObject var style: DockDividerStyle

    var body: some View {
        Capsule()
            .fill(style.color)
            .frame(width: style.width)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
