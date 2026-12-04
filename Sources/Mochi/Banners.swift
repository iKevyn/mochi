import AppKit

/// "Só o do Mochi": tira o banner/alerta nativo de todos os apps (bits 8 e 16 de `flags` em com.apple.ncprefs),
/// mantendo Central de Notificações, som e badge. Guarda o estilo original pra devolver se desligar.
enum Banners {
    private static let suite = "com.apple.ncprefs" as CFString
    private static let styleBits = 8 | 16
    private static let saveKey = "bannersOriginais"

    /// Chamado no início e a cada minuto (pega app novo que ganhou banner padrão).
    static func enforce() {
        guard var apps = CFPreferencesCopyAppValue("apps" as CFString, suite) as? [[String: Any]] else { return }
        var saved = UserDefaults.standard.dictionary(forKey: saveKey) as? [String: Int] ?? [:]
        var changed = false
        for i in apps.indices {
            guard let id = apps[i]["bundle-id"] as? String, let flags = apps[i]["flags"] as? Int,
                  flags & styleBits != 0, id != "dev.kevyn.mochi" else { continue }
            if saved[id] == nil { saved[id] = flags & styleBits }
            apps[i]["flags"] = flags & ~styleBits
            changed = true
        }
        guard changed else { return }
        UserDefaults.standard.set(saved, forKey: saveKey)
        write(apps)
    }

    static func restore() {
        guard var apps = CFPreferencesCopyAppValue("apps" as CFString, suite) as? [[String: Any]] else { return }
        let saved = UserDefaults.standard.dictionary(forKey: saveKey) as? [String: Int] ?? [:]
        for i in apps.indices {
            guard let id = apps[i]["bundle-id"] as? String, let flags = apps[i]["flags"] as? Int, let bits = saved[id] else { continue }
            apps[i]["flags"] = (flags & ~styleBits) | bits
        }
        UserDefaults.standard.removeObject(forKey: saveKey)
        write(apps)
    }

    private static func write(_ apps: [[String: Any]]) {
        CFPreferencesSetAppValue("apps" as CFString, apps as CFArray, suite)
        CFPreferencesAppSynchronize(suite)
        // o usernoted só relê os estilos ao reiniciar
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["usernoted", "NotificationCenter"]
        try? p.run()
    }
}
