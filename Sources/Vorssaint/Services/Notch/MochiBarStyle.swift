// SPDX-License-Identifier: GPL-3.0-or-later
// Fork (Mochi): choose between the dynamic island and a plain menu bar item.

import AppKit

enum MochiBarStyle: String, CaseIterable, Identifiable {
    case island
    case menuBar = "menubar"

    static let key = "forkIslandStyle"
    static let didChange = Notification.Name("dev.kevyn.mochi.barStyleChanged")

    var id: String { rawValue }
    var label: String { self == .island ? "Ilha dinâmica" : "Barra de menus" }

    static var current: MochiBarStyle {
        MochiBarStyle(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .island
    }

    /// The island stays running (its services feed the menu bar item) but its
    /// windows never order in while this is on.
    static var isMenuBar: Bool { current == .menuBar }

    static func apply(_ style: MochiBarStyle) {
        UserDefaults.standard.set(style.rawValue, forKey: key)
        if style == .menuBar {
            for window in NSApp.windows where window is NotchPanel { window.orderOut(nil) }
        } else if AppFeature.notch.isAvailable {
            // Bring the island back the same way a preference change does.
            NotchService.shared.stop(restoreCapture: false)
            NotchService.shared.syncWithPreferences()
        }
        NotificationCenter.default.post(name: didChange, object: nil)
        MochiMenuBarController.shared.sync()
    }
}
