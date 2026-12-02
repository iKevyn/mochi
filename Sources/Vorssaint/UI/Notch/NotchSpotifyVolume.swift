// Fork (Mochi): Spotify's own volume (not the Mac's) as a slider on the
// island's music page, shown while Spotify is the player.

import AppKit
import SwiftUI

@MainActor
final class SpotifyVolume: ObservableObject {
    static let shared = SpotifyVolume()
    nonisolated static let bundleID = "com.spotify.client"

    /// 0...1, nil until read.
    @Published private(set) var level: Double?
    private let queue = DispatchQueue(label: "mochi.spotify-volume")
    private var pending: Double?
    private var writing = false
    private var lastWrite = Date.distantPast

    static var isPlayer: Bool {
        NotchMusicService.shared.playback?.track.appBundleIdentifier == bundleID
    }

    func refresh() {
        // Right after a drag Spotify still reports the old value for a moment.
        guard !writing, Date().timeIntervalSince(lastWrite) > 1 else { return }
        queue.async {
            let value = Self.run("tell application id \"\(Self.bundleID)\" to get sound volume")?.int32Value
            DispatchQueue.main.async {
                if let value { self.level = Double(value) / 100 }
            }
        }
    }

    func set(_ value: Double) {
        level = value
        pending = value
        lastWrite = Date()
        guard !writing else { return }
        flush()
    }

    private func flush() {
        guard let value = pending else { writing = false; return }
        pending = nil
        writing = true
        let percent = Int((value * 100).rounded())
        queue.async {
            _ = Self.run("tell application id \"\(Self.bundleID)\" to set sound volume to \(percent)")
            DispatchQueue.main.async {
                self.lastWrite = Date()
                self.flush()
            }
        }
    }

    nonisolated private static func run(_ source: String) -> NSAppleEventDescriptor? {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty == false else { return nil }
        var error: NSDictionary?
        return NSAppleScript(source: source)?.executeAndReturnError(&error)
    }
}

struct NotchSpotifyVolumeRow: View {
    var tint: Color = .white
    @ObservedObject private var volume = SpotifyVolume.shared

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                .frame(width: 18)
            if let level = volume.level {
                NotchLevelSlider(value: Binding(get: { level }, set: { volume.set($0) }),
                                 label: "Volume do Spotify", tint: tint, trackThickness: 8, easesChanges: true)
                    .frame(height: 24)
            } else {
                Text("Volume do Spotify").font(.system(size: 10)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            }
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                .frame(width: 22)
        }
        .frame(height: 28)
        .help("Volume do Spotify")
        .task {
            // Follows changes made in Spotify itself while the page is open.
            while !Task.isCancelled {
                volume.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
