import AppKit

@MainActor
final class SearchModel: ObservableObject {
    enum Mode { case search, clipboard }

    @Published var mode: Mode = .search
    @Published var query = "" { didSet { if query != oldValue { selected = 0; refresh() } } }
    @Published private(set) var items: [Item] = []
    @Published var selected = 0
    weak var panel: SearchPanel?
    private var fileWork: DispatchWorkItem?
    private var generation = 0

    var killFilter: String? {
        let q = query.lowercased()
        for p in ["matar ", "kill ", "mata "] where q.hasPrefix(p) { return String(query.dropFirst(p.count)).trimmingCharacters(in: .whitespaces) }
        return q == "matar" || q == "kill" ? "" : nil
    }

    var placeholder: String {
        mode == .clipboard ? "o que você copiou?" : "o que vamos fazer?"
    }

    var symbol: String {
        if mode == .clipboard { return "doc.on.clipboard" }
        return killFilter != nil ? "xmark.octagon" : "magnifyingglass"
    }

    func open(_ m: Mode) {
        mode = m
        if !query.isEmpty { query = "" } else { refresh() }
        selected = 0
        Apps.shared.refresh()
    }

    func refresh() {
        generation += 1
        fileWork?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)
        var list: [Item]

        if mode == .clipboard {
            list = Clipboard.shared.items(filter: q, model: self)
        } else if let k = killFilter {
            list = Processes.items(filter: k, model: self)
        } else if q.isEmpty {
            list = []   // abre fechadinho; os resultados aparecem conforme digita
        } else {
            var all = Answers.items() + Apps.shared.items() + Actions.items(model: self) + Actions.more() + Folders.items() + MacSettings.items()
            all = all.compactMap { item in
                guard let s = ([item.title] + item.keywords).compactMap({ Match.score($0, q) }).max() else { return nil }
                var i = item
                i.score = s + Int(min(Usage.value(item.id) * 40, 400)) + (item.id.hasPrefix("app.") ? 30 : 0)
                return i
            }
            if let c = Calc.item(q) { all.append(c) }
            if let v = Volume.item(q) { all.append(v) }
            if let u = Web.item(q) { all.append(u) }
            all.sort { $0.score > $1.score }
            list = Array(all.prefix(9))
            if q.count >= 2 { list += HandOff.items(q) }
            if q.count >= 3 { scheduleFiles(q) }
        }
        items = list
        selected = min(selected, max(list.count - 1, 0))
        panel?.fit()
    }

    /// Vazio: o que você mais usa.
    private func recents() -> [Item] {
        let all = Apps.shared.items() + Actions.items(model: self) + Actions.more() + Folders.items() + MacSettings.items()
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return Usage.top.compactMap { byID[$0] }.prefix(8).map { $0 }
    }

    private func scheduleFiles(_ q: String) {
        let gen = generation
        let w = DispatchWorkItem { [weak self] in
            Files.search(q) { files in
                guard let self, self.generation == gen, !files.isEmpty else { return }
                // arquivos entram antes do Claude/Firefox
                let tail = self.items.filter { $0.id.hasPrefix("ho.") }
                self.items = self.items.filter { !$0.id.hasPrefix("ho.") } + files + tail
                self.panel?.fit()
            }
        }
        fileWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: w)
    }

    func move(_ d: Int) {
        guard !items.isEmpty else { return }
        selected = (selected + d + items.count) % items.count
    }

    func run(alt: Bool = false) {
        guard items.indices.contains(selected) else { return }
        let item = items[selected]
        if item.countsUsage { Usage.bump(item.id) }
        if !item.keepOpen { panel?.hide() }
        if alt, let a = item.alt { a() } else { item.run() }
    }

    /// ⌘⌫ no clipboard apaga o item.
    func deleteSelected() {
        guard mode == .clipboard, items.indices.contains(selected) else { return }
        let id = items[selected].id.replacingOccurrences(of: "clip.", with: "")
        if let e = Clipboard.shared.entries.first(where: { $0.id.uuidString == id }) { Clipboard.shared.remove(e) }
        refresh()
    }
}
