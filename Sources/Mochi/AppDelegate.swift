import AppKit
import Carbon
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = SearchModel()
    var panel: SearchPanel!
    var hotKeys: [HotKey] = []
    var statusMenu: StatusMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Clipboard.shared.start()
        Apps.shared.refresh()
        panel = SearchPanel(model: model)
        model.panel = panel
        Notices.shared.searchPanel = panel
        Notices.shared.start()
        statusMenu = StatusMenu(app: self)

        hotKeys.append(HotKey(keyCode: UInt32(kVK_Space), modifiers: cmdKey) { [weak self] in self?.toggle(.search) })
        hotKeys.append(HotKey(keyCode: UInt32(kVK_ANSI_V), modifiers: optionKey) { [weak self] in self?.toggle(.clipboard) })
        // os mesmos do Mochi antigo: ⌘4 print, ⌘O copiar texto da tela
        hotKeys.append(HotKey(keyCode: UInt32(kVK_ANSI_4), modifiers: cmdKey) { MainActor.assumeIsolated { Actions.screenshot() } })
        hotKeys.append(HotKey(keyCode: UInt32(kVK_ANSI_O), modifiers: cmdKey) { MainActor.assumeIsolated { Actions.ocr() } })

        // Abre sozinho no login (só registra uma vez; dá pra tirar em Ajustes > Geral > Itens de Início).
        if !UserDefaults.standard.bool(forKey: "loginItemRegistrado") {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "loginItemRegistrado")
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        toggle(.search)
        return false
    }

    func toggle(_ mode: SearchModel.Mode) {
        if panel.isVisible && model.mode == mode {
            panel.hide()
        } else {
            model.open(mode)
            panel.show()
        }
    }
}
