import AppKit
import Vision

// MARK: - Apps

final class Apps {
    static let shared = Apps()
    private(set) var list: [(name: String, path: String)] = []
    private var loadedAt = Date.distantPast

    func refresh(force: Bool = false) {
        guard force || Date().timeIntervalSince(loadedAt) > 60 else { return }
        loadedAt = Date()
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            let roots = ["/Applications", "/Applications/Utilities", "/System/Applications",
                         "/System/Applications/Utilities", NSHomeDirectory() + "/Applications",
                         "/System/Library/CoreServices/Applications"]
            var seen = Set<String>(), out: [(String, String)] = []
            func add(_ dir: String, depth: Int) {
                for f in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] {
                    let p = dir + "/" + f
                    if f.hasSuffix(".app") {
                        var name = fm.displayName(atPath: p)
                        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
                        if seen.insert(name).inserted { out.append((name, p)) }
                    } else if depth > 0, !f.hasPrefix("."), (try? fm.attributesOfItem(atPath: p)[.type] as? FileAttributeType) == .typeDirectory {
                        add(p, depth: depth - 1)
                    }
                }
            }
            for r in roots { add(r, depth: r == "/Applications" ? 1 : 0) }
            DispatchQueue.main.async { self.list = out }
        }
    }

    func items() -> [Item] {
        list.map { a in
            Item(id: "app." + a.path, title: a.name, subtitle: "App", icon: .file(a.path), hint: "Abrir",
                 run: { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: a.path),
                                                           configuration: NSWorkspace.OpenConfiguration()) },
                 alt: { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: a.path)]) })
        }
    }
}

// MARK: - Ações

@MainActor
enum Actions {
    static func items(model: SearchModel) -> [Item] {
        [
            Item(id: "acao.escuro", title: "Modo escuro", subtitle: "Liga/desliga o tema escuro do Mac",
                 icon: .symbol("circle.lefthalf.filled"), keywords: ["dark mode", "tema escuro", "claro"], run: toggleDark),
            Item(id: "acao.print", title: "Tirar print", subtitle: "Seleciona uma área; salva na Mesa e copia",
                 icon: .symbol("camera.viewfinder"), keywords: ["screenshot", "captura"], run: screenshot),
            Item(id: "acao.gravar", title: "Gravar tela", subtitle: "Abre a barra de captura do macOS",
                 icon: .symbol("record.circle"), keywords: ["screen recorder", "gravação"], run: {
                     NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"))
                 }),
            Item(id: "acao.ocr", title: "Copiar texto da tela", subtitle: "Seleciona uma área e copia o texto dela",
                 icon: .symbol("text.viewfinder"), keywords: ["ocr", "ler texto"], run: ocr),
            Item(id: "acao.matar", title: "Matar processo", subtitle: "Lista o que está rodando (ou digite: matar nome)",
                 icon: .symbol("xmark.octagon"), keywords: ["kill", "forçar encerrar", "travou"], keepOpen: true, run: { model.query = "matar " }),
            Item(id: "acao.clipboard", title: "Histórico do clipboard", subtitle: "⌥V",
                 icon: .symbol("doc.on.clipboard"), keywords: ["copiados", "colar"], keepOpen: true, run: { model.open(.clipboard) }),
            Item(id: "acao.limparclip", title: "Limpar histórico do clipboard", subtitle: "Apaga tudo que o Mochi guardou",
                 icon: .symbol("trash"), run: { Clipboard.shared.clear() }),
            Item(id: "acao.sair", title: "Sair do Mochi", subtitle: "⌘Espaço e ⌥V param até abrir de novo",
                 icon: .symbol("power"), run: { NSApp.terminate(nil) }),
        ]
    }

    static func toggleDark() {
        let src = "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
        DispatchQueue.global().async { NSAppleScript(source: src)?.executeAndReturnError(nil) }
    }

    static func screenshot() {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd 'às' HH.mm.ss"
        let path = NSHomeDirectory() + "/Desktop/Print \(f.string(from: Date())).png"
        run("/usr/sbin/screencapture", ["-i", path]) {
            guard let img = NSImage(contentsOfFile: path) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([img])
        }
    }

    static func ocr() {
        let path = NSTemporaryDirectory() + "mochi-ocr.png"
        try? FileManager.default.removeItem(atPath: path)
        run("/usr/sbin/screencapture", ["-i", path]) {
            guard let img = NSImage(contentsOfFile: path),
                  let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let req = VNRecognizeTextRequest { r, _ in
                let lines = (r.results as? [VNRecognizedTextObservation] ?? []).compactMap { $0.topCandidates(1).first?.string }
                let text = lines.joined(separator: "\n")
                DispatchQueue.main.async {
                    guard !text.isEmpty else { NSSound.beep(); return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
            }
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["pt-BR", "en-US"]
            req.usesLanguageCorrection = true
            DispatchQueue.global().async { try? VNImageRequestHandler(cgImage: cg).perform([req]) }
        }
    }

    static func run(_ exe: String, _ args: [String], then: @escaping () -> Void) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.terminationHandler = { _ in DispatchQueue.main.async(execute: then) }
        try? p.run()
    }
}

// MARK: - Ajustes do Mac

enum MacSettings {
    static let panes: [(String, String, String)] = [
        ("Wi‑Fi", "com.apple.wifi-settings-extension", "wifi"),
        ("Bluetooth", "com.apple.BluetoothSettings", "dot.radiowaves.left.and.right"),
        ("Rede", "com.apple.Network-Settings.extension", "network"),
        ("Notificações", "com.apple.Notifications-Settings.extension", "bell.badge"),
        ("Som", "com.apple.Sound-Settings.extension", "speaker.wave.2"),
        ("Foco", "com.apple.Focus-Settings.extension", "moon"),
        ("Geral", "com.apple.systempreferences.GeneralSettings", "gearshape"),
        ("Aparência", "com.apple.Appearance-Settings.extension", "circle.lefthalf.filled"),
        ("Acessibilidade", "com.apple.Accessibility-Settings.extension", "accessibility"),
        ("Central de Controle", "com.apple.ControlCenter-Settings.extension", "switch.2"),
        ("Mesa e Dock", "com.apple.Desktop-Settings.extension", "dock.rectangle"),
        ("Telas (Monitores)", "com.apple.Displays-Settings.extension", "display"),
        ("Papel de parede", "com.apple.Wallpaper-Settings.extension", "photo"),
        ("Bateria", "com.apple.Battery-Settings.extension", "battery.75percent"),
        ("Tela bloqueada", "com.apple.Lock-Screen-Settings.extension", "lock"),
        ("Privacidade e Segurança", "com.apple.settings.PrivacySecurity.extension", "hand.raised"),
        ("Itens de início", "com.apple.LoginItems-Settings.extension", "power"),
        ("Armazenamento", "com.apple.settings.Storage", "internaldrive"),
        ("Teclado", "com.apple.Keyboard-Settings.extension", "keyboard"),
        ("Trackpad", "com.apple.Trackpad-Settings.extension", "rectangle.and.hand.point.up.left"),
        ("Mouse", "com.apple.Mouse-Settings.extension", "computermouse"),
        ("Atualização de Software", "com.apple.Software-Update-Settings.extension", "arrow.down.circle"),
        ("Usuários e Grupos", "com.apple.Users-Groups-Settings.extension", "person.2"),
        ("Impressoras", "com.apple.Print-Scan-Settings.extension", "printer"),
    ]

    static func items() -> [Item] {
        panes.map { p in
            Item(id: "ajuste." + p.1, title: p.0, subtitle: "Ajustes do Sistema", icon: .symbol(p.2), run: {
                if let u = URL(string: "x-apple.systempreferences:" + p.1) { NSWorkspace.shared.open(u) }
            })
        }
    }
}

// MARK: - Matar processo

enum Processes {
    struct Proc { let pid: pid_t; let cpu: Double; let memMB: Double; let user: String; let path: String; let name: String }

    static func list() -> [Proc] {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axo", "pid=,pcpu=,rss=,user=,comm="]
        p.standardOutput = pipe
        try? p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let me = getpid()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard parts.count == 5, let pid = pid_t(parts[0]), pid != me, pid > 1 else { return nil }
            let path = String(parts[4])
            return Proc(pid: pid, cpu: Double(parts[1]) ?? 0, memMB: (Double(parts[2]) ?? 0) / 1024,
                        user: String(parts[3]), path: path, name: (path as NSString).lastPathComponent)
        }
    }

    @MainActor
    static func items(filter: String, model: SearchModel) -> [Item] {
        let apps = Dictionary(NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0) },
                              uniquingKeysWith: { a, _ in a })
        var rows: [(Proc, Int)] = []
        for p in list() {
            let name = apps[p.pid]?.localizedName ?? p.name
            if filter.isEmpty { rows.append((p, Int(p.cpu * 10))) }
            else if let s = Match.score(name, filter) { rows.append((p, s * 10 + Int(p.cpu))) }
        }
        rows.sort { $0.1 > $1.1 }
        return rows.prefix(40).map { p, _ in
            let app = apps[p.pid]
            let name = app?.localizedName ?? p.name
            let mem = p.memMB >= 1024 ? String(format: "%.1f GB", p.memMB / 1024) : String(format: "%.0f MB", p.memMB)
            let icon: ItemIcon = app?.bundleURL.map { .file($0.path) } ?? .symbol("gearshape.2")
            return Item(id: "kill.\(p.pid)", title: name,
                        subtitle: String(format: "PID %d · CPU %.1f%% · %@", p.pid, p.cpu, mem) + (p.user == NSUserName() ? "" : " · " + p.user),
                        icon: icon, hint: "↵ encerrar  ⌘↵ forçar", countsUsage: false, keepOpen: true,
                        run: { kill(p, force: false, model: model) },
                        alt: { kill(p, force: true, model: model) })
        }
    }

    @MainActor
    static func kill(_ p: Proc, force: Bool, model: SearchModel) {
        let r = Darwin.kill(p.pid, force ? SIGKILL : SIGTERM)
        if r != 0 && errno == EPERM {
            // processo de outro usuário (root): pede a senha
            let sig = force ? "-9" : "-15"
            DispatchQueue.global().async {
                NSAppleScript(source: "do shell script \"/bin/kill \(sig) \(p.pid)\" with administrator privileges")?
                    .executeAndReturnError(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model.refresh() }
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model.refresh() }
    }
}

// MARK: - Arquivos (Spotlight do macOS por baixo)

enum Files {
    static func search(_ q: String, completion: @escaping ([Item]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
            p.arguments = ["-onlyin", NSHomeDirectory(), "-name", q]
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            try? p.run()
            // mata se demorar
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { if p.isRunning { p.terminate() } }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let bad = ["/Library/", "/.", "node_modules", "/.build/", "/build/", ".app/"]
            let paths = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
                .filter { path in !bad.contains(where: { path.contains($0) }) }
            let scored = paths.compactMap { path -> (String, Int)? in
                guard let s = Match.score((path as NSString).lastPathComponent, q) else { return nil }
                return (path, s - path.split(separator: "/").count * 5)
            }.sorted { $0.1 > $1.1 }.prefix(6)
            let home = NSHomeDirectory()
            let items = scored.map { path, s in
                Item(id: "file." + path, title: (path as NSString).lastPathComponent,
                     subtitle: (path as NSString).deletingLastPathComponent.replacingOccurrences(of: home, with: "~"),
                     icon: .file(path), hint: "⌘↵ mostrar no Finder", countsUsage: false, score: s - 300,
                     run: { NSWorkspace.shared.open(URL(fileURLWithPath: path)) },
                     alt: { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) })
            }
            DispatchQueue.main.async { completion(items) }
        }
    }
}

// MARK: - Claude (Bento) e Firefox

enum HandOff {
    static func items(_ text: String) -> [Item] {
        var out: [Item] = []
        if let bento = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "dev.kevyn.dashi") {
            out.append(Item(id: "ho.claude", title: text, subtitle: "Perguntar ao Claude", icon: .file(bento.path),
                            countsUsage: false, score: -500, run: { askClaude(text, app: bento) }))
        }
        let ff = ["/Applications/Firefox Developer Edition.app", "/Applications/Firefox.app"]
            .first { FileManager.default.fileExists(atPath: $0) }
        out.append(Item(id: "ho.web", title: text, subtitle: ff == nil ? "Pesquisar na web" : "Pesquisar no Firefox",
                        icon: ff.map { .file($0) } ?? .symbol("globe"), countsUsage: false, score: -510, run: {
            var c = URLComponents(string: "https://www.google.com/search")!
            c.queryItems = [URLQueryItem(name: "q", value: text)]
            guard let url = c.url else { return }
            if let ff { NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: ff), configuration: NSWorkspace.OpenConfiguration()) }
            else { NSWorkspace.shared.open(url) }
        }))
        return out
    }

    /// Bento escuta dev.kevyn.dashi.ask quando aberto; fechado, recebe --ask ao abrir.
    static func askClaude(_ text: String, app: URL) {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "dev.kevyn.dashi").isEmpty {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("dev.kevyn.dashi.ask"), object: text, userInfo: nil, deliverImmediately: true)
            NSRunningApplication.runningApplications(withBundleIdentifier: "dev.kevyn.dashi").first?.activate()
            return
        }
        let c = NSWorkspace.OpenConfiguration()
        c.arguments = ["--ask", text]
        c.activates = true
        NSWorkspace.shared.openApplication(at: app, configuration: c)
    }
}

// MARK: - Calculadora

enum Calc {
    static func item(_ q: String) -> Item? {
        let s = q.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "x", with: "*")
            .replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
        guard s.rangeOfCharacter(from: CharacterSet(charactersIn: "+-*/^%(")) != nil,
              s.allSatisfy({ "0123456789.+-*/^%() ".contains($0) }),
              s.contains(where: \.isNumber) else { return nil }
        var p = Parser(Array(s.filter { $0 != " " }))
        guard let v = p.expr(), p.i == p.c.count, v.isFinite else { return nil }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "pt_BR"); f.numberStyle = .decimal; f.maximumFractionDigits = 10
        let text = f.string(from: NSNumber(value: v)) ?? "\(v)"
        return Item(id: "calc", title: "= " + text, subtitle: "↵ copia o resultado", icon: .symbol("equal.circle"),
                    countsUsage: false, score: 2000, run: {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(f.string(from: NSNumber(value: v))?.replacingOccurrences(of: ".", with: "") ?? "\(v)", forType: .string)
        })
    }

    struct Parser {
        let c: [Character]; var i = 0
        init(_ c: [Character]) { self.c = c }
        mutating func peek() -> Character? { i < c.count ? c[i] : nil }
        mutating func expr() -> Double? {
            guard var v = term() else { return nil }
            while let o = peek(), o == "+" || o == "-" { i += 1; guard let r = term() else { return nil }; v = o == "+" ? v + r : v - r }
            return v
        }
        mutating func term() -> Double? {
            guard var v = power() else { return nil }
            while let o = peek(), o == "*" || o == "/" || o == "%" {
                i += 1
                if o == "%" && (peek() == nil || "+-*/)".contains(peek()!)) { v /= 100; continue }
                guard let r = power() else { return nil }
                v = o == "*" ? v * r : o == "/" ? v / r : v.truncatingRemainder(dividingBy: r)
            }
            return v
        }
        mutating func power() -> Double? {
            guard let b = unary() else { return nil }
            if peek() == "^" { i += 1; guard let e = power() else { return nil }; return pow(b, e) }
            return b
        }
        mutating func unary() -> Double? {
            if peek() == "-" { i += 1; return unary().map { -$0 } }
            if peek() == "+" { i += 1; return unary() }
            if peek() == "(" { i += 1; let v = expr(); guard peek() == ")" else { return nil }; i += 1; return v }
            var s = ""
            while let ch = peek(), ch.isNumber || ch == "." { s.append(ch); i += 1 }
            return Double(s)
        }
    }
}
