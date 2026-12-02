// SPDX-License-Identifier: GPL-3.0-or-later
// Fork (Mochi): chamada de voz/vídeo como atividade da ilha.

import AppKit
import Combine
import CoreAudio

/// Uma chamada em andamento num app de chamada (WhatsApp, ZapFast, FaceTime).
struct NotchCall: Equatable {
    let pid: pid_t
    let bundleID: String
    let name: String
    var start: Date
    /// true quando o início veio do cronômetro do próprio app
    var synced = false
}

/// Percebe uma chamada pelo microfone: o CoreAudio diz quais processos estão
/// gravando agora (macOS 14+, sem permissão nenhuma). Um app de chamada que
/// abre o mic e segura por alguns segundos está numa call; ela termina
/// quando ele solta o mic. Apps que seguram o mic o tempo todo (o ZapFast
/// deixa aberto) só contam quando abrem o mic depois do Mochi ter visto
/// eles sem mic.
final class NotchCallService: ObservableObject {
    static let shared = NotchCallService()

    @Published private(set) var call: NotchCall?
    /// mic mutado na call (lido do botão do próprio app)
    @Published private(set) var muted = false
    /// o app tem botão de desligar que a ilha consegue apertar
    @Published private(set) var canHangUp = false

    /// apps de chamada (bundle id → nome curto)
    static let apps: [String: String] = [
        "net.whatsapp.WhatsApp": "WhatsApp",
        "desktop.WhatsApp": "WhatsApp",
        "me.paolino.fastsapp": "ZapFast",
        "com.apple.FaceTime": "FaceTime",
    ]
    /// seguram o mic aberto fora de call: precisam de uma "subida" vista
    private static let holdsMic: Set<String> = ["me.paolino.fastsapp"]

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: "forkCallActivity") as? Bool ?? true
    }

    private var timer: Timer?
    private var firstSeen: [pid_t: Date] = [:]
    /// apps que já estavam com o mic aberto quando foram vistos pela 1ª vez
    private var baseline: Set<pid_t> = []
    private var seenWithoutMic: Set<pid_t> = []
    private var misses = 0

    func start() {
        guard timer == nil, Self.enabled else { return }
        poll()
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate(); timer = nil
        call = nil
        if systemMuted { SystemMicMute.set(false); systemMuted = false }
    }

    /// traz o app da chamada pra frente
    func activate() {
        guard let call, let app = NSRunningApplication(processIdentifier: call.pid) else { return }
        app.activate()
    }

    private func poll() {
        let now = Date()
        let recording = Self.recordingCallApps()
        let ids = Set(recording.map(\.pid))
        // quem é de chamada e está sem mic agora
        for app in NSWorkspace.shared.runningApplications {
            guard let bid = app.bundleIdentifier, Self.apps[bid] != nil else { continue }
            if !ids.contains(app.processIdentifier) {
                seenWithoutMic.insert(app.processIdentifier)
                baseline.remove(app.processIdentifier)
            }
        }
        for r in recording where Self.holdsMic.contains(r.bundleID) && !seenWithoutMic.contains(r.pid) {
            baseline.insert(r.pid)
        }
        firstSeen = firstSeen.filter { ids.contains($0.key) }
        for r in recording where firstSeen[r.pid] == nil { firstSeen[r.pid] = now }

        if let current = call {
            if ids.contains(current.pid) { misses = 0; syncIfNeeded(); refreshButtons(); return }
            misses += 1
            // ~4s sem mic = acabou (o WhatsApp solta o mic rapidinho ao trocar de aparelho)
            if misses >= 3 {
                call = nil; misses = 0
                muteButton = nil; endButton = nil; canHangUp = false
                if systemMuted { SystemMicMute.set(false); systemMuted = false }
                muted = false
            }
            return
        }
        guard let r = recording.first(where: { !baseline.contains($0.pid) }),
              let seen = firstSeen[r.pid], now.timeIntervalSince(seen) >= 2 else { return }
        call = NotchCall(pid: r.pid, bundleID: r.bundleID, name: Self.apps[r.bundleID] ?? r.bundleID, start: seen)
        misses = 0
        timerElement = nil
        nextSync = .distantPast
    }

    // MARK: mutar / desligar (botões do próprio app, via Acessibilidade)

    private var muteButton: AXUIElement?
    private var endButton: AXUIElement?
    private var buttonsCheckedAt = Date.distantPast
    private var refreshingButtons = false
    /// sem botão de mute no app: muta o mic do sistema
    private var systemMuted = false
    private let buttonQueue = DispatchQueue(label: "mochi.call.buttons", qos: .userInitiated)

    enum Control { case volume, mute, end }
    /// botão da cápsula embaixo do mouse (a janela da ilha recebe o clique, não o SwiftUI)
    @Published var hovered: Control?

    func pressHovered() {
        switch hovered {
        case .volume: openVolume()
        case .mute: toggleMute()
        case .end: hangUp()
        case nil: activate()
        }
        Self.log("clique na cápsula: \(String(describing: hovered))")
    }

    /// abre a ilha no Mixer (volume por app), pra baixar o som da call
    func openVolume() {
        hovered = nil
        NotchService.shared.open(.mixer)
    }

    func toggleMute() {
        guard call != nil else { return }
        let r = muteButton.map { AXUIElementPerformAction($0, kAXPressAction as CFString) }
        Self.log("mutar: botão=\(muteButton != nil) resultado=\(r.map { "\($0.rawValue)" } ?? "-")")
        if r == .success {
            muted.toggle()   // já mostra; o próximo refresh confirma pelo botão
            buttonsCheckedAt = Date().addingTimeInterval(-10)
            return
        }
        // FaceTime/sem botão achado: mic do sistema
        systemMuted.toggle()
        SystemMicMute.set(systemMuted)
        muted = systemMuted
    }

    func hangUp() {
        guard let b = endButton else { Self.log("desligar: sem botão"); activate(); return }
        let r = AXUIElementPerformAction(b, kAXPressAction as CFString)
        Self.log("desligar: resultado=\(r.rawValue)")
    }

    /// acha os botões (1x por call, de novo se sumirem) e lê o estado do mute
    private func refreshButtons() {
        guard let current = call, !refreshingButtons, AXIsProcessTrusted(),
              Date().timeIntervalSince(buttonsCheckedAt) >= 1.4 else { return }
        refreshingButtons = true
        let known = (muteButton, endButton)
        let systemMuted = self.systemMuted
        buttonQueue.async { [weak self] in
            var mute = known.0, end = known.1
            if mute.flatMap({ Self.label(of: $0) }) == nil || end.flatMap({ Self.label(of: $0) }) == nil {
                let found = Self.findButtons(pid: current.pid)
                mute = found.mute; end = found.end
            }
            let state = mute.flatMap { Self.label(of: $0) }.map(Self.isMutedLabel)
            DispatchQueue.main.async {
                guard let self, self.call?.pid == current.pid else { return }
                self.refreshingButtons = false
                self.buttonsCheckedAt = Date()
                self.muteButton = mute; self.endButton = end
                if self.canHangUp != (end != nil) { self.canHangUp = end != nil }
                let m = state ?? systemMuted
                if self.muted != m { self.muted = m }
            }
        }
    }

    private static func clean(_ raw: String) -> String {
        raw.unicodeScalars.filter { !(0x200E...0x200F).contains($0.value) && !(0x202A...0x202E).contains($0.value)
            && !(0x2066...0x2069).contains($0.value) }
            .reduce(into: "") { $0.unicodeScalars.append($1) }.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func label(of el: AXUIElement) -> String? {
        let parts = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap { text(el, $0) }
            .map(clean).filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// WhatsApp: "mute off" = falando, "mute on" = mutado
    static func isMutedLabel(_ l: String) -> Bool {
        l.contains("mute on") || l.contains("unmute") || l.contains("ativar som") || l.contains("desmutar")
            || l.contains("mudo ativado") || l.contains("silenciado")
    }

    private static func isMuteLabel(_ l: String) -> Bool {
        (l.contains("mute") || l.contains("mudo") || l.contains("silenciar") || l.contains("microfone"))
            && !l.contains("selection") && !l.contains("seleção") && !l.contains("device") && !l.contains("dispositivo")
    }

    private static func isEndLabel(_ l: String) -> Bool {
        ["leave call", "end call", "hang up", "encerrar", "desligar", "sair da chamada", "sair da ligação"].contains { l.contains($0) }
    }

    private static func findButtons(pid: pid_t) -> (mute: AXUIElement?, end: AXUIElement?) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v) == .success,
              let windows = v as? [AXUIElement] else { return (nil, nil) }
        var mute: AXUIElement?, end: AXUIElement?
        var stack: [(AXUIElement, Int)] = windows.map { ($0, 0) }
        var visited = 0
        while let (el, depth) = stack.popLast(), visited < 6000, mute == nil || end == nil {
            visited += 1
            if text(el, kAXRoleAttribute) == (kAXButtonRole as String), let l = label(of: el) {
                if end == nil, isEndLabel(l) { end = el }
                else if mute == nil, isMuteLabel(l) { mute = el }
            }
            guard depth < 40 else { continue }
            var c: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &c) == .success,
               let kids = c as? [AXUIElement] {
                stack.append(contentsOf: kids.reversed().map { ($0, depth + 1) })
            }
        }
        log("botões: mute=\(mute.flatMap(label(of:)) ?? "-") end=\(end.flatMap(label(of:)) ?? "-")")
        return (mute, end)
    }

    // MARK: cronômetro do app (Acessibilidade)

    /// O tempo na ilha é o mesmo do app: acha o texto do cronômetro na
    /// janela da call (o único "m:ss" que anda sozinho; horários de mensagem
    /// ficam parados), e acerta o início no instante em que o segundo vira.
    private var timerElement: AXUIElement?
    private var nextSync = Date.distantPast
    private var syncing = false
    private let syncQueue = DispatchQueue(label: "mochi.call.sync", qos: .utility)
    private static let clockRegex = try! NSRegularExpression(pattern: #"^(?:(\d{1,2}):)?(\d{1,2}):(\d{2})$"#)

    private func syncIfNeeded() {
        guard let current = call, !syncing, Date() >= nextSync else { return }
        syncing = true
        let element = timerElement
        Task.detached(priority: .utility) {
            var found: AXUIElement?
            var start: Date?
            if AXIsProcessTrusted() {
                found = element.flatMap { Self.seconds(of: $0) != nil ? $0 : nil } ?? Self.findTimer(pid: current.pid)
                start = found.flatMap { Self.alignedStart($0) }
            }
            if start == nil { start = await Self.ocrStart(pid: current.pid) }
            let result = start
            let foundElement = found
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.syncing = false
                self.timerElement = foundElement
                // achou: confere de novo em 30s; ainda chamando (sem cronômetro): tenta em 3s
                self.nextSync = Date().addingTimeInterval(result == nil ? 3 : 30)
                guard let result, var c = self.call, c.pid == current.pid else { return }
                if !c.synced || abs(c.start.timeIntervalSince(result)) > 0.3 {
                    c.start = result; c.synced = true
                    self.call = c
                }
            }
        }
    }

    /// OCR da janela, repetido até o segundo virar (~0,2s de precisão)
    private static func ocrStart(pid: pid_t) async -> Date? {
        guard let first = await NotchCallOCR.read(pid: pid) else { return nil }
        var last = first
        for _ in 0..<8 {
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let r = await NotchCallOCR.read(pid: pid) else { break }
            if r.seconds != first.seconds {
                // virou entre a leitura anterior e esta: o meio das duas
                let flip = last.at.addingTimeInterval(r.at.timeIntervalSince(last.at) / 2)
                return flip.addingTimeInterval(-TimeInterval(r.seconds))
            }
            last = r
        }
        return first.at.addingTimeInterval(-TimeInterval(first.seconds) - 0.5)
    }

    /// só com `defaults write com.vorssaint.utils.dev forkCallDebug -bool true`
    static func log(_ line: String) {
        if UserDefaults.standard.bool(forKey: "forkCallDebug") { debugLog(line) }
    }

    private static func text(_ el: AXUIElement, _ attr: String) -> String? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return nil }
        return v as? String
    }

    static func parse(_ raw: String) -> Int? {
        let s = raw.unicodeScalars.filter { !(0x200E...0x200F).contains($0.value) && !(0x202A...0x202E).contains($0.value) && !(0x2066...0x2069).contains($0.value) }
            .reduce(into: "") { $0.unicodeScalars.append($1) }.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let m = clockRegex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        func n(_ i: Int) -> Int? { Range(m.range(at: i), in: s).flatMap { Int(s[$0]) } }
        guard let mm = n(2), let ss = n(3), ss < 60 else { return nil }
        return (n(1) ?? 0) * 3600 + mm * 60 + ss
    }

    private static func seconds(of el: AXUIElement) -> Int? {
        for attr in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] as [String] {
            if let t = text(el, attr), let v = parse(t) { return v }
        }
        return nil
    }

    /// textos com cara de "m:ss" em todas as janelas do app; o cronômetro é o que anda
    private static var dumpTree = false

    private static func findTimer(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v) == .success,
              let windows = v as? [AXUIElement] else { return nil }
        var candidates: [(AXUIElement, Int)] = []
        var visited = 0
        var stack: [(AXUIElement, Int)] = windows.map { ($0, 0) }
        while let (el, depth) = stack.popLast(), visited < 6000 {
            visited += 1
            if dumpTree {
                let role = text(el, kAXRoleAttribute) ?? "?"
                let bits = [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute, kAXIdentifierAttribute]
                    .compactMap { text(el, $0) }.filter { !$0.isEmpty }.map { String($0.prefix(60)) }
                log(String(repeating: "  ", count: depth) + role + " " + bits.joined(separator: " | "))
            }
            if let s = seconds(of: el) { candidates.append((el, s)); if candidates.count > 300 { break } }
            guard depth < 40 else { continue }
            var c: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &c) == .success,
               let kids = c as? [AXUIElement] {
                stack.append(contentsOf: kids.reversed().map { ($0, depth + 1) })
            }
        }
        dumpTree = false
        guard !candidates.isEmpty else { return nil }
        Thread.sleep(forTimeInterval: 1.15)
        let moving = candidates.first { el, before in
            guard let now = seconds(of: el) else { return false }
            return now > before && now - before <= 3
        }
        return moving?.0
    }

    /// espera o segundo virar pra saber o início com precisão de ~50ms
    private static func alignedStart(_ el: AXUIElement) -> Date? {
        guard let first = seconds(of: el) else { return nil }
        let limit = Date().addingTimeInterval(1.3)
        while Date() < limit {
            Thread.sleep(forTimeInterval: 0.04)
            guard let v = seconds(of: el) else { return nil }
            if v != first { return Date().addingTimeInterval(-TimeInterval(v)) }
        }
        return Date().addingTimeInterval(-TimeInterval(first) - 0.5)
    }

    private static func debugLog(_ line: String) {
        let url = URL(fileURLWithPath: "/tmp/mochi-call.log")
        let data = Data("\(Date()) \(line)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() }
        else { try? data.write(to: url) }
    }

    // MARK: CoreAudio

    private struct Recorder { let pid: pid_t; let bundleID: String }

    private static func prop<T>(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector, _ v: inout T) -> Bool {
        var a = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal,
                                           mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(id, &a, 0, nil, &size, $0) == noErr }
    }

    private static func recordingCallApps() -> [Recorder] {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        var out: [Recorder] = []
        for id in ids {
            var input: UInt32 = 0
            guard prop(id, kAudioProcessPropertyIsRunningInput, &input), input != 0 else { continue }
            var pid: pid_t = 0
            guard prop(id, kAudioProcessPropertyPID, &pid), let app = owner(of: pid),
                  let bid = app.bundleIdentifier, Self.apps[bid] != nil,
                  !out.contains(where: { $0.pid == app.processIdentifier }) else { continue }
            out.append(Recorder(pid: app.processIdentifier, bundleID: bid))
        }
        return out
    }

    /// processo auxiliar (Helper, WebKit) → o .app que a pessoa vê
    private static func owner(of pid: pid_t) -> NSRunningApplication? {
        guard let p = NSRunningApplication(processIdentifier: pid) else { return nil }
        if let bid = p.bundleIdentifier, apps[bid] != nil { return p }
        if let path = p.bundleURL?.path, let r = path.range(of: ".app/") {
            let outer = String(path[..<r.lowerBound]) + ".app"
            return NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == outer }
        }
        return nil
    }
}

enum NotchCallSupport {
    static let symbol = "phone.fill"
    /// botões de mutar/desligar na cápsula
    static let buttonSide: CGFloat = 22
    static let buttonGap: CGFloat = 5

    static func elapsedText(since start: Date, now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(start)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// o mesmo formato com 8 no lugar dos dígitos, pra medir a largura
    static func readingShape(since start: Date, now: Date) -> String {
        String(elapsedText(since: start, now: now).map { $0.isNumber ? "8" : $0 })
    }
}

/// mute do mic padrão do sistema (pra app sem botão de mute que a ilha alcance)
enum SystemMicMute {
    private static var saved: Float32?

    static func set(_ on: Bool) {
        var dev = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &dev) == noErr, dev != 0
        else { return }
        var m = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioObjectPropertyScopeInput,
                                           mElement: kAudioObjectPropertyElementMain)
        var settable: DarwinBoolean = false
        if AudioObjectHasProperty(dev, &m), AudioObjectIsPropertySettable(dev, &m, &settable) == noErr, settable.boolValue {
            var v: UInt32 = on ? 1 : 0
            AudioObjectSetPropertyData(dev, &m, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
            return
        }
        var vol = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioObjectPropertyScopeInput,
                                             mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(dev, &vol) else { return }
        var fsize = UInt32(MemoryLayout<Float32>.size)
        if on {
            var cur: Float32 = 1
            AudioObjectGetPropertyData(dev, &vol, 0, nil, &fsize, &cur)
            if saved == nil { saved = cur }
            var zero: Float32 = 0
            AudioObjectSetPropertyData(dev, &vol, 0, nil, fsize, &zero)
        } else if var back = saved {
            AudioObjectSetPropertyData(dev, &vol, 0, nil, fsize, &back)
            saved = nil
        }
    }
}
