import AppKit
import ApplicationServices

/// Histórico do clipboard: texto, imagem e arquivos. Ignora senhas (tipos "concealed").
@MainActor
final class Clipboard {
    static let shared = Clipboard()

    struct Entry: Codable, Identifiable {
        var id = UUID()
        var kind: String            // text | image | files
        var text: String = ""
        var image: String? = nil    // arquivo png na pasta do Mochi
        var files: [String] = []
        var app: String = ""
        var appPath: String? = nil
        var date = Date()
    }

    private(set) var entries: [Entry] = []
    private var lastCount = NSPasteboard.general.changeCount
    private var ownCount = -1
    private let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Mochi", isDirectory: true)
        try? FileManager.default.createDirectory(at: d.appendingPathComponent("imagens"), withIntermediateDirectories: true)
        return d
    }()
    private var file: URL { dir.appendingPathComponent("clipboard.json") }
    private let maxEntries = 300, maxImages = 40

    func start() {
        if let d = try? Data(contentsOf: file), let e = try? JSONDecoder().decode([Entry].self, from: d) { entries = e }
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { Clipboard.shared.poll() }
        }
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastCount else { return }
        lastCount = pb.changeCount
        guard pb.changeCount != ownCount else { return }
        let types = pb.types ?? []
        let skip = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"]
        if types.contains(where: { skip.contains($0.rawValue) }) { return }

        let front = NSWorkspace.shared.frontmostApplication
        var e = Entry(kind: "text", app: front?.localizedName ?? "", appPath: front?.bundleURL?.path)
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            e.kind = "files"; e.files = urls.map(\.path)
            e.text = urls.map(\.lastPathComponent).joined(separator: ", ")
        } else if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            e.text = s
        } else if let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            let name = e.id.uuidString + ".png"
            try? png.write(to: dir.appendingPathComponent("imagens/" + name))
            e.kind = "image"; e.image = name
            e.text = "Imagem \(Int(img.size.width))×\(Int(img.size.height))"
        } else { return }

        // repetido sobe pro topo
        entries.removeAll { $0.kind == e.kind && $0.kind != "image" && $0.text == e.text && $0.files == e.files }
        entries.insert(e, at: 0)
        trim()
        save()
    }

    private func trim() {
        if entries.count > maxEntries { entries.suffix(from: maxEntries).forEach(deleteImage); entries = Array(entries.prefix(maxEntries)) }
        var imgs = 0
        entries.removeAll { e in
            guard e.kind == "image" else { return false }
            imgs += 1
            if imgs > maxImages { deleteImage(e); return true }
            return false
        }
    }

    private func deleteImage(_ e: Entry) {
        if let i = e.image { try? FileManager.default.removeItem(at: dir.appendingPathComponent("imagens/" + i)) }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(entries) { try? d.write(to: file, options: .atomic) }
    }

    func clear() {
        entries.forEach(deleteImage)
        entries = []
        save()
    }

    func remove(_ e: Entry) {
        deleteImage(e)
        entries.removeAll { $0.id == e.id }
        save()
    }

    func imageURL(_ e: Entry) -> URL? { e.image.map { dir.appendingPathComponent("imagens/" + $0) } }

    /// Põe no clipboard e (se tiver permissão de Acessibilidade) cola com ⌘V no app da frente.
    func paste(_ e: Entry, andPaste: Bool) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch e.kind {
        case "files": pb.writeObjects(e.files.map { URL(fileURLWithPath: $0) as NSURL })
        case "image": if let u = imageURL(e), let img = NSImage(contentsOf: u) { pb.writeObjects([img]) }
        default: pb.setString(e.text, forType: .string)
        }
        ownCount = pb.changeCount
        // sobe pro topo
        if let i = entries.firstIndex(where: { $0.id == e.id }) {
            var moved = entries.remove(at: i); moved.date = Date(); entries.insert(moved, at: 0); save()
        }
        guard andPaste else { return }
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(opts) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            let src = CGEventSource(stateID: .combinedSessionState)
            let down = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true)
            let up = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: false)
            down?.flags = .maskCommand; up?.flags = .maskCommand
            down?.post(tap: .cghidEventTap); up?.post(tap: .cghidEventTap)
        }
    }

    func items(filter: String, model: SearchModel) -> [Item] {
        let rel = RelativeDateTimeFormatter()
        rel.locale = Locale(identifier: "pt_BR"); rel.unitsStyle = .short
        var out: [Item] = []
        for e in entries {
            var score = 0
            if !filter.isEmpty {
                guard let s = Match.score(e.text, filter) else { continue }
                score = s
            }
            let line = e.text.split(whereSeparator: \.isNewline).first.map(String.init)?
                .trimmingCharacters(in: .whitespaces) ?? e.text
            let icon: ItemIcon
            if e.kind == "image", let u = imageURL(e), let img = NSImage(contentsOf: u) { icon = .image(img) }
            else if e.kind == "files", let f = e.files.first { icon = .file(f) }
            else if let p = e.appPath { icon = .file(p) }
            else { icon = .symbol("doc.on.clipboard") }
            let lines = e.text.split(whereSeparator: \.isNewline).count
            let sub = [e.app, rel.localizedString(for: e.date, relativeTo: Date()), lines > 1 ? "\(lines) linhas" : ""]
                .filter { !$0.isEmpty }.joined(separator: " · ")
            out.append(Item(id: "clip." + e.id.uuidString, title: String(line.prefix(140)), subtitle: sub, icon: icon,
                            hint: "↵ colar  ⌘↵ só copiar", countsUsage: false, score: score,
                            run: { Clipboard.shared.paste(e, andPaste: true) },
                            alt: { Clipboard.shared.paste(e, andPaste: false) }))
            if out.count >= 60 { break }
        }
        if !filter.isEmpty { out.sort { $0.score > $1.score } }
        return out
    }
}
