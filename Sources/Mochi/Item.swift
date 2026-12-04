import AppKit

enum ItemIcon {
    case file(String)
    case symbol(String)
    case image(NSImage)
}

/// Uma linha do Spotlight. `run` = ↵, `alt` = ⌘↵.
struct Item: Identifiable {
    let id: String
    let title: String
    var subtitle: String = ""
    var icon: ItemIcon = .symbol("circle")
    var hint: String = ""          // texto pequeno à direita (ex.: "⌘↵ forçar")
    var keywords: [String] = []    // outros nomes que também acham a linha (ex.: "battery")
    var countsUsage = true
    var keepOpen = false           // não fecha o painel depois de rodar (ex.: matar processo)
    var score = 0
    let run: () -> Void
    var alt: (() -> Void)? = nil
}

enum Match {
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    /// Nota da busca: nil = não bate. Exato > começo > começo de palavra > contém > iniciais/subsequência.
    static func score(_ text: String, _ query: String) -> Int? {
        let q = fold(query).trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return 0 }
        let t = fold(text)
        if t == q { return 1000 }
        if t.hasPrefix(q) { return 800 - min(t.count, 100) }
        let words = t.split(whereSeparator: { " -_.()".contains($0) })
        if words.contains(where: { $0.hasPrefix(q) }) { return 600 - min(t.count, 100) }
        if t.contains(q) { return 400 - min(t.count, 100) }
        let initials = String(words.compactMap(\.first))
        if initials.hasPrefix(q) { return 350 }
        // subsequência (ex.: "wb" acha "Wave Board")
        var it = t.makeIterator()
        for c in q where c != " " {
            var found = false
            while let x = it.next() { if x == c { found = true; break } }
            if !found { return nil }
        }
        return q.count >= 2 ? 150 : nil
    }
}

/// Uso com meia-vida de 7 dias: o que você abre mais sobe.
enum Usage {
    private static let key = "uso"
    static func bump(_ id: String) {
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:]
        all[id] = [value(id) + 1, Date().timeIntervalSince1970]
        UserDefaults.standard.set(all, forKey: key)
    }
    static func value(_ id: String) -> Double {
        guard let all = UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]],
              let v = all[id], v.count == 2 else { return 0 }
        let days = (Date().timeIntervalSince1970 - v[1]) / 86400
        return v[0] * pow(0.5, days / 7)
    }
    static var top: [String] {
        let all = UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:]
        return all.keys.sorted { value($0) > value($1) }
    }
}

enum IconCache {
    nonisolated(unsafe) private static var cache: [String: NSImage] = [:]
    static func file(_ path: String) -> NSImage {
        if let i = cache[path] { return i }
        let i = NSWorkspace.shared.icon(forFile: path)
        i.size = NSSize(width: 64, height: 64)
        cache[path] = i
        return i
    }
}
