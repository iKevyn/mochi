import AppKit

// Mochi: Spotlight próprio (⌘Espaço) + histórico do clipboard (⌥V). Nada mais.
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
