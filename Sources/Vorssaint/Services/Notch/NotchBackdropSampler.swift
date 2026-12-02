// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ScreenCaptureKit
import SwiftUI

/// How bright the screen is behind the glass island, so its tint can deepen
/// over light wallpapers and windows and keep white content legible, and
/// relax again over dark ones. Fork addition: the stock glass uses one fixed
/// dim, which washes the island out over anything bright.
@MainActor
final class NotchBackdropLuminance: ObservableObject {
    static let shared = NotchBackdropLuminance()

    /// 0 = black behind the glass, 1 = white. Nil until a reading lands, or
    /// for good when Screen Recording is not granted.
    @Published private(set) var luminance: Double?

    /// The system's Liquid Glass look (Settings > Appearance, Clear to
    /// Tinted), the same knob the Dock and menu bar follow: 0 = clear,
    /// 1 = tinted. Fork addition so the island matches them.
    @Published private(set) var systemTint: Double = NotchBackdropLuminance.readSystemTint()

    private var defaultsObserver: NSObjectProtocol?

    private init() {
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { NotchBackdropLuminance.shared.refreshSystemTint() }
        }
    }

    nonisolated static func readSystemTint() -> Double {
        guard UserDefaults.standard.object(forKey: "NSGlassTintAmount") != nil else { return 0 }
        return min(max(UserDefaults.standard.double(forKey: "NSGlassTintAmount"), 0), 1)
    }

    func refreshSystemTint() {
        let value = Self.readSystemTint()
        guard abs(value - systemTint) > 0.005 else { return }
        withAnimation(.easeInOut(duration: 0.35)) { systemTint = value }
    }

    /// The dim `NotchSurfaceBackground.dockShade` always lays down: almost
    /// none with clear glass, a real tint with tinted glass.
    /// Fork (Mochi): black laid over the clear glass while the island is
    /// open (Settings slider, darker to lighter). Resting stays clear.
    nonisolated static let openDimKey = "forkOpenDim"
    nonisolated static let openDimDefault = 0.6
    nonisolated static let openDimMax = 0.85

    var baseDim: Double { 0.30 * systemTint }  // Fork (Mochi): no dim at all with Clear, like the menu bar

    /// The extra black laid over the glass's own resting dim, 0...1.
    var extraDim: Double {
        // Without a reading, assume a mid-bright backdrop rather than the
        // lightest case: readable everywhere, still glass over dark ones.
        let lum = luminance ?? 0.75
        // The dark regular glass passes roughly 80% of what is behind it;
        // keep the light that reaches the white text under ~0.32.
        let floor = min(max(1 - 0.32 / max(0.80 * lum, 0.001), baseDim), 0.58)  // Fork (Mochi): clearer glass (was 0.22 / 0.72)
        let adaptive = 1 - (1 - floor) / (1 - baseDim)
        // Clear system glass keeps only part of the legibility tint, tinted
        // glass a little more than before.
        return min(adaptive * (0.45 + 0.75 * systemTint), 0.8)
    }

#if compiler(>=6.2)
    /// Fork (Mochi): the same glass the menu bar and Dock wear. With the
    /// system on Clear (Transparente) that is `.clear`, not the frosted
    /// `.regular`, which reads lighter than the native bar.
    @available(macOS 26, *)
    var systemGlass: Glass { systemTint < 0.5 ? .clear : .regular }
#endif

    fileprivate func publish(_ value: Double) {
        let smoothed = luminance.map { $0 + (value - $0) * 0.6 } ?? value
        guard luminance.map({ abs($0 - smoothed) > 0.02 }) ?? true else { return }
        withAnimation(.easeInOut(duration: 0.45)) { luminance = smoothed }
    }

    fileprivate func clear() {
        guard luminance != nil else { return }
        luminance = nil
    }
}

/// Reads the pixels under the island every ~1.5 s while its glass is
/// showing: a tiny ScreenCaptureKit shot of the panel's rect with this app's
/// own windows left out, averaged on the CPU.
@MainActor
final class NotchBackdropSampler {
    private weak var panel: NSPanel?
    private let isGlassShowing: () -> Bool
    private var timer: Timer?
    private var inFlight = false
    private var content: SCShareableContent?
    private var contentStamp: TimeInterval = 0

    init(panel: NSPanel, isGlassShowing: @escaping () -> Bool) {
        self.panel = panel
        self.isGlassShowing = isGlassShowing
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    deinit { timer?.invalidate() }

    func invalidate() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard !inFlight, let panel, panel.isVisible, panel.alphaValue > 0.01, isGlassShowing() else { return }
        NotchBackdropLuminance.shared.refreshSystemTint()
        // Fork (Mochi): reading the screen behind the glass costs CPU every
        // 1.5 s; off by default, the glass keeps a fixed legibility tint.
        guard UserDefaults.standard.bool(forKey: "forkBackdropSampler") else {
            NotchBackdropLuminance.shared.clear()
            return
        }
        guard CGPreflightScreenCaptureAccess() else {
            NotchBackdropLuminance.shared.clear()
            return
        }
        guard let screen = panel.screen,
              let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { return }
        // Cocoa's bottom-left global rect into the display's top-left points.
        let frame = panel.frame.intersection(screen.frame)
        guard frame.width >= 4, frame.height >= 4 else { return }
        let source = CGRect(x: frame.minX - screen.frame.minX,
                            y: screen.frame.maxY - frame.maxY,
                            width: frame.width, height: frame.height)
        inFlight = true
        let now = ProcessInfo.processInfo.systemUptime
        let cached = now - contentStamp < 5 ? content : nil
        Task { [weak self] in
            let value = await Self.sample(displayID: displayID, source: source, cached: cached) { fresh in
                self?.content = fresh
                self?.contentStamp = ProcessInfo.processInfo.systemUptime
            }
            guard let self else { return }
            self.inFlight = false
            if let value { NotchBackdropLuminance.shared.publish(value) }
        }
    }

    private static func sample(displayID: CGDirectDisplayID, source: CGRect,
                               cached: SCShareableContent?,
                               store: @MainActor (SCShareableContent) -> Void) async -> Double? {
        var content = cached
        if content == nil {
            content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            if let content { store(content) }
        }
        guard let content, let display = content.displays.first(where: { $0.displayID == displayID }) else { return nil }
        let own = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = source
        config.width = 24
        config.height = 6
        config.showsCursor = false
        config.colorSpaceName = CGColorSpace.sRGB
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        else { return nil }
        return luminance(of: image)
    }

    /// Mean luminance leaning toward the brightest cells: a white window
    /// under one side of the island hurts legibility even over dark wallpaper.
    nonisolated private static func luminance(of image: CGImage) -> Double? {
        let w = 24, h = 6
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var values: [Double] = []
        values.reserveCapacity(w * h)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            values.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
        }
        values.sort()
        let mean = values.reduce(0, +) / Double(values.count)
        let bright = values[Int(Double(values.count - 1) * 0.85)]
        return 0.55 * mean + 0.45 * bright
    }
}
