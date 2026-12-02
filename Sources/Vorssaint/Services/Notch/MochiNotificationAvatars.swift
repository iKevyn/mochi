// SPDX-License-Identifier: GPL-3.0-or-later
// Fork (Mochi): a picture for a notification instead of its app icon.
// Spotify / Spotifast: the cover of what is playing.
//
// Public snapshot note: the private build also looked up WhatsApp chat photos
// through a personal local bridge. That lookup was removed from this snapshot;
// every other app keeps its regular icon.

import AppKit

final class MochiNotificationAvatars: ObservableObject {
    static let shared = MochiNotificationAvatars()

    static let musicApps: Set<String> = ["Spotify", "Spotifast"]

    @Published private(set) var images: [String: NSImage] = [:]

    static var isOn: Bool { UserDefaults.standard.object(forKey: "forkNotificationAvatars") as? Bool ?? true }

    /// The picture for this notification, or nil to keep the app icon.
    func image(app: String, title: String) -> NSImage? {
        guard Self.isOn else { return nil }
        if Self.musicApps.contains(app) { return NotchMusicService.shared.artwork }
        return nil
    }
}
