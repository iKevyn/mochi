import AppKit
import IOKit.ps

private func copy(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
}

private func sh(_ exe: String, _ args: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    try? p.run()
}

private func script(_ src: String) {
    DispatchQueue.global().async { NSAppleScript(source: src)?.executeAndReturnError(nil) }
}

// MARK: - Respostas na hora (digita "bateria" e já vê)

enum Answers {
    static func items() -> [Item] {
        var out: [Item] = []
        if let b = battery() {
            let state = b.charging ? "carregando" : b.plugged ? "na tomada" : "na bateria"
            out.append(Item(id: "resp.bateria", title: "\(b.percent)%", subtitle: "Bateria · " + state,
                            icon: .symbol(b.charging || b.plugged ? "battery.100.bolt" : "battery.75"), hint: "↵ copia",
                            keywords: ["bateria", "battery", "carga"], countsUsage: false, run: { copy("\(b.percent)%") }))
        }
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
           let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity {
            let f = ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
            let t = ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)
            out.append(Item(id: "resp.disco", title: "\(f) livres", subtitle: "Armazenamento · de \(t)", icon: .symbol("internaldrive"),
                            hint: "↵ abre Armazenamento", keywords: ["armazenamento", "disco", "espaço", "storage", "hd", "ssd"],
                            countsUsage: false, run: {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!)
                            }))
        }
        let m = memory()
        out.append(Item(id: "resp.memoria", title: String(format: "%.1f de %.0f GB usados", m.used, m.total).replacingOccurrences(of: ".", with: ","),
                        subtitle: "Memória", icon: .symbol("memorychip"), hint: "↵ abre o Monitor de Atividade",
                        keywords: ["memória", "memoria", "ram", "memory"], countsUsage: false, run: {
                            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                        }))
        let now = Date()
        let hora = now.formatted(.dateTime.hour().minute().locale(Locale(identifier: "pt_BR")))
        out.append(Item(id: "resp.hora", title: hora, subtitle: "Hora", icon: .symbol("clock"), hint: "↵ copia",
                        keywords: ["hora", "horas", "time", "relógio"], countsUsage: false, run: { copy(hora) }))
        let data = now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "pt_BR")))
        out.append(Item(id: "resp.data", title: data, subtitle: "Hoje", icon: .symbol("calendar"), hint: "↵ copia",
                        keywords: ["data", "hoje", "dia", "date"], countsUsage: false, run: { copy(data) }))
        if let ip = localIP() {
            out.append(Item(id: "resp.ip", title: ip, subtitle: "IP na rede", icon: .symbol("network"), hint: "↵ copia",
                            keywords: ["ip", "endereço", "rede", "wifi", "wi-fi"], countsUsage: false, run: { copy(ip) }))
        }
        return out
    }

    static func battery() -> (percent: Int, charging: Bool, plugged: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return (cur * 100 / max, d[kIOPSIsChargingKey] as? Bool ?? false,
                    (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue)
        }
        return nil
    }

    static func memory() -> (used: Double, total: Double) {
        let total = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard ok == KERN_SUCCESS else { return (0, total) }
        let page = Double(vm_kernel_page_size)
        // igual ao Monitor de Atividade: app + com fio + comprimida
        let used = (Double(stats.internal_page_count) - Double(stats.purgeable_count) + Double(stats.wire_count)
                    + Double(stats.compressor_page_count)) * page / 1_073_741_824
        return (used, total)
    }

    static func localIP() -> String? {
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return nil }
        defer { freeifaddrs(addrs) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let a = p {
            let name = String(cString: a.pointee.ifa_name)
            if a.pointee.ifa_addr.pointee.sa_family == UInt8(AF_INET), name.hasPrefix("en") {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(a.pointee.ifa_addr, socklen_t(a.pointee.ifa_addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                return String(cString: host)
            }
            p = a.pointee.ifa_next
        }
        return nil
    }
}

// MARK: - Mais ações do Mochi antigo

extension Actions {
    nonisolated(unsafe) static var caffeinate: Process?

    static func more() -> [Item] {
        var out: [Item] = [
            Item(id: "acao.acordado30", title: "Manter acordado 30 min", subtitle: "O Mac não dorme nem apaga a tela",
                 icon: .symbol("cup.and.saucer"), keywords: ["keep awake", "cafe", "café", "não dormir"], run: { awake(1800) }),
            Item(id: "acao.acordado1h", title: "Manter acordado 1 hora", subtitle: "O Mac não dorme nem apaga a tela",
                 icon: .symbol("cup.and.saucer"), keywords: ["keep awake", "cafe", "café", "não dormir"], run: { awake(3600) }),
            Item(id: "acao.acordado", title: "Manter acordado sem limite", subtitle: "Até você mandar parar",
                 icon: .symbol("cup.and.saucer.fill"), keywords: ["keep awake", "cafe", "café", "não dormir"], run: { awake(nil) }),
            Item(id: "acao.bloquear", title: "Bloquear tela", subtitle: "Pede a senha pra voltar",
                 icon: .symbol("lock"), keywords: ["lock", "travar"], run: lock),
            Item(id: "acao.protecao", title: "Proteção de tela", icon: .symbol("sparkles.tv"),
                 keywords: ["screensaver", "screen saver"], run: { sh("/usr/bin/open", ["-a", "ScreenSaverEngine"]) }),
            Item(id: "acao.apagartela", title: "Apagar a tela", subtitle: "Desliga o monitor agora",
                 icon: .symbol("display"), keywords: ["display off", "desligar tela"], run: { sh("/usr/bin/pmset", ["displaysleepnow"]) }),
            Item(id: "acao.lixeira", title: "Esvaziar Lixeira", icon: .symbol("trash.slash"), keywords: ["empty trash", "lixo"],
                 run: { script("tell application \"Finder\" to empty the trash") }),
            Item(id: "acao.ejetar", title: "Ejetar discos", subtitle: "Todos os discos externos e imagens",
                 icon: .symbol("eject"), keywords: ["eject", "pendrive", "hd externo"],
                 run: { script("tell application \"Finder\" to eject (every disk whose ejectable is true)") }),
            Item(id: "acao.ocultos", title: "Mostrar/esconder arquivos ocultos", subtitle: "No Finder",
                 icon: .symbol("eye"), keywords: ["hidden files", "ocultos"], run: { finderToggle("AppleShowAllFiles", def: false) }),
            Item(id: "acao.iconesmesa", title: "Mostrar/esconder ícones da mesa", subtitle: "Mesa limpa pra print/call",
                 icon: .symbol("menubar.dock.rectangle"), keywords: ["desktop icons", "desktop", "mesa"], run: { finderToggle("CreateDesktop", def: true) }),
            Item(id: "acao.fechartodos", title: "Fechar todos os apps", subtitle: "Menos o Finder",
                 icon: .symbol("xmark.app"), keywords: ["quit all", "fechar tudo"], run: { quitAll() }),
            Item(id: "acao.fecharoutros", title: "Fechar todos menos o da frente",
                 icon: .symbol("xmark.app"), keywords: ["quit others", "fechar outros"], run: { quitAll(keepFront: true) }),
            Item(id: "acao.mudo", title: "Mudo", subtitle: "Liga/desliga o som", icon: .symbol("speaker.slash"),
                 keywords: ["mute", "silenciar", "som"], run: {
                     script("set volume output muted (not (output muted of (get volume settings)))")
                 }),
            Item(id: "acao.repouso", title: "Repouso", subtitle: "Põe o Mac pra dormir", icon: .symbol("moon.zzz"),
                 keywords: ["sleep", "dormir"], run: { sh("/usr/bin/pmset", ["sleepnow"]) }),
            Item(id: "acao.reiniciar", title: "Reiniciar o Mac", subtitle: "⌘↵ pra confirmar", icon: .symbol("arrow.clockwise"),
                 hint: "⌘↵ confirma", keywords: ["restart", "reboot"], keepOpen: true, run: { NSSound.beep() },
                 alt: { script("tell application \"System Events\" to restart") }),
            Item(id: "acao.desligar", title: "Desligar o Mac", subtitle: "⌘↵ pra confirmar", icon: .symbol("power"),
                 hint: "⌘↵ confirma", keywords: ["shutdown", "desligar"], keepOpen: true, run: { NSSound.beep() },
                 alt: { script("tell application \"System Events\" to shut down") }),
        ]
        let on = Notices.enabled
        out.append(Item(id: "acao.notificacoes", title: on ? "Desligar notificações no Mochi" : "Ligar notificações no Mochi",
                        subtitle: on ? "Volta só o banner normal do Mac" : "Mostra as notificações na pílula de vidro no topo",
                        icon: .symbol(on ? "bell.slash" : "bell"), keywords: ["notificações", "notificacoes", "avisos"],
                        countsUsage: false, run: { Notices.enabled.toggle() }))
        if let c = caffeinate, c.isRunning {
            out.insert(Item(id: "acao.acordadoparar", title: "Parar de manter acordado", subtitle: "O Mac volta a dormir normal",
                            icon: .symbol("cup.and.saucer"), keywords: ["keep awake", "cafe", "café"], countsUsage: false,
                            run: { caffeinate?.terminate(); caffeinate = nil }), at: 0)
        }
        return out
    }

    static func awake(_ seconds: Int?) {
        caffeinate?.terminate()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        p.arguments = ["-di"] + (seconds.map { ["-t", String($0)] } ?? [])
        try? p.run()
        caffeinate = p
    }

    static func finderToggle(_ key: String, def: Bool) {
        let cur = UserDefaults(suiteName: "com.apple.finder")?.object(forKey: key) as? Bool ?? def
        sh("/usr/bin/defaults", ["write", "com.apple.finder", key, "-bool", cur ? "false" : "true"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { sh("/usr/bin/killall", ["Finder"]) }
    }

    static func quitAll(keepFront: Bool = false) {
        let front = keepFront ? NSWorkspace.shared.frontmostApplication?.processIdentifier : nil
        for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular {
            if a.bundleIdentifier == "com.apple.finder" || a.processIdentifier == getpid() || a.processIdentifier == front { continue }
            a.terminate()
        }
    }

    static func lock() {
        // mesmo que ⌃⌘Q
        typealias F = @convention(c) () -> Void
        if let h = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
           let sym = dlsym(h, "SACLockScreenImmediate") {
            unsafeBitCast(sym, to: F.self)()
        } else {
            sh("/usr/bin/pmset", ["displaysleepnow"])
        }
    }
}

// MARK: - Pastas que você abre muito

enum Folders {
    static func items() -> [Item] {
        let h = NSHomeDirectory()
        let list: [(String, String, [String])] = [
            ("Downloads", h + "/Downloads", ["transferências"]),
            ("Mesa", h + "/Desktop", ["desktop"]),
            ("Documentos", h + "/Documents", ["documents"]),
            ("Trabalho", h + "/Documents/Trabalho.nosync/claude", ["claude", "projetos"]),
            ("Imagens", h + "/Pictures", ["pictures", "fotos"]),
            ("Aplicativos", "/Applications", ["applications"]),
            ("Lixeira", h + "/.Trash", ["trash"]),
        ]
        return list.filter { FileManager.default.fileExists(atPath: $0.1) }.map { f in
            Item(id: "folder." + f.1, title: f.0, subtitle: f.1.replacingOccurrences(of: h, with: "~"), icon: .file(f.1),
                 keywords: f.2, run: { NSWorkspace.shared.open(URL(fileURLWithPath: f.1)) })
        }
    }
}

// MARK: - "volume 30"

enum Volume {
    static func item(_ q: String) -> Item? {
        let parts = q.lowercased().split(separator: " ")
        guard parts.count == 2, ["volume", "vol", "som"].contains(String(parts[0])), let v = Int(parts[1]), (0...100).contains(v) else { return nil }
        return Item(id: "volume", title: "Volume em \(v)%", icon: .symbol("speaker.wave.2"), countsUsage: false, score: 1900,
                    run: { script("set volume output volume \(v)") })
    }
}

// MARK: - Digitou um site

enum Web {
    static func item(_ q: String) -> Item? {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.contains(" "), t.contains("."), !t.hasSuffix("."),
              t.range(of: #"^(https?://)?[\w-]+(\.[\w-]+)+(/\S*)?$"#, options: .regularExpression) != nil,
              t.rangeOfCharacter(from: .letters) != nil,
              let url = URL(string: t.hasPrefix("http") ? t : "https://" + t) else { return nil }
        return Item(id: "site", title: "Abrir " + t, subtitle: "Site", icon: .symbol("safari"), countsUsage: false, score: 1500,
                    run: { NSWorkspace.shared.open(url) })
    }
}
