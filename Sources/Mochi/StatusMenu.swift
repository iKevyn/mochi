import AppKit
import ServiceManagement

/// Ícone do Mochi na menu bar com as configurações.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private weak var app: AppDelegate?

    init(app: AppDelegate) {
        self.app = app
        super.init()
        item.button?.image = StatusMenu.glyph()
        item.button?.toolTip = "Mochi"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    /// Carinha de mochi em linha (template: segue a cor da barra).
    static func glyph() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 14), flipped: false) { r in
            let body = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: 15, height: 11), xRadius: 5.5, yRadius: 5.5)
            body.lineWidth = 1.4
            NSColor.black.setStroke(); body.stroke()
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: 5.6, y: 5.6, width: 1.9, height: 2.6)).fill()
            NSBezierPath(ovalIn: NSRect(x: 10.5, y: 5.6, width: 1.9, height: 2.6)).fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(menu, "Abrir Spotlight", key: " ", mods: [.command]) { [weak self] in self?.app?.toggle(.search) }
        add(menu, "Histórico do clipboard", key: "v", mods: [.option]) { [weak self] in self?.app?.toggle(.clipboard) }
        menu.addItem(.separator())

        let sizes = NSMenu()
        for (i, s) in Layout.sizes.enumerated() {
            let w = Int(380 * s.scale)
            let it = add(sizes, "\(s.name)  ·  \(w) px") { Layout.sizeIndex = i }
            it.state = Layout.sizeIndex == i ? .on : .off
        }
        let sizeItem = NSMenuItem(title: "Tamanho do Spotlight", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizes
        menu.addItem(sizeItem)

        add(menu, "Notificações no Mochi", state: Notices.enabled) { Notices.enabled.toggle() }
        add(menu, "Abrir com o Mac", state: SMAppService.mainApp.status == .enabled) {
            if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
            else { try? SMAppService.mainApp.register() }
        }
        menu.addItem(.separator())
        add(menu, "Sair do Mochi", key: "q", mods: [.command]) { NSApp.terminate(nil) }
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, key: String = "", mods: NSEvent.ModifierFlags = [],
                     state: Bool? = nil, _ action: @escaping () -> Void) -> NSMenuItem {
        let it = ClosureItem(title: title, keyEquivalent: key, action: action)
        it.keyEquivalentModifierMask = mods
        if let state { it.state = state ? .on : .off }
        menu.addItem(it)
        return it
    }
}

final class ClosureItem: NSMenuItem {
    private let run: () -> Void
    init(title: String, keyEquivalent: String, action: @escaping () -> Void) {
        run = action
        super.init(title: title, action: #selector(fire), keyEquivalent: keyEquivalent)
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { MainActor.assumeIsolated { run() } }
}
