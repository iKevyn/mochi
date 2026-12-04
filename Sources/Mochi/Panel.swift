import AppKit
import SwiftUI

enum Layout {
    // no lugar da antiga ilha (topo, no meio); tamanho escolhido na menu bar
    static let sizes: [(name: String, scale: CGFloat)] = [("Mínimo", 0.86), ("Pequeno", 1), ("Médio", 1.16), ("Grande", 1.34)]
    static var sizeIndex: Int {
        get { min(max(UserDefaults.standard.object(forKey: "tamanhoSpotlight") as? Int ?? 1, 0), sizes.count - 1) }
        set { UserDefaults.standard.set(newValue, forKey: "tamanhoSpotlight") }
    }
    static var s: CGFloat { sizes[sizeIndex].scale }
    static func f(_ x: CGFloat) -> CGFloat { (x * s * 2).rounded() / 2 }
    static var width: CGFloat { f(380) }
    static var header: CGFloat { f(36) }
    static var row: CGFloat { f(32) }
    static let maxRows = 7
    static var pad: CGFloat { f(5) }
    static var radius: CGFloat { f(18) }
    static let topGap: CGFloat = 5
}

/// Painel flutuante que não rouba o foco do app da frente (pra colar do clipboard no lugar certo).
@MainActor
final class SearchPanel: NSPanel {
    let model: SearchModel
    let field = QueryTextField()

    init(model: SearchModel) {
        self.model = model
        super.init(contentRect: NSRect(x: 0, y: 0, width: Layout.width, height: Layout.header),
                   styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu   // por cima da barra de menus, como a ilha
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        animationBehavior = .utilityWindow
        field.model = model
        let host = NSHostingView(rootView: SearchView(model: model, field: field))
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        hide()
    }

    func show() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        topY = screen.frame.maxY - Layout.topGap
        originX = screen.frame.midX - Layout.width / 2
        // nasce como uma pílula pequena no topo e cresce (jeito de ilha)
        let final = target()
        let start = NSRect(x: final.midX - 60, y: topY - 22, width: 120, height: 22)
        setFrame(start, display: false)
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        field.font = .systemFont(ofSize: Layout.f(13.5), weight: .medium)
        makeFirstResponder(field)
        field.stringValue = model.query
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.22
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.25, 0.4, 1)
            animator().setFrame(final, display: true)
            animator().alphaValue = 1
        }
    }

    func hide() {
        guard isVisible else { return }
        orderOut(nil)
    }

    private var topY: CGFloat = 600
    private var originX: CGFloat = 0

    /// Altura acompanha o número de linhas; o topo fica parado.
    func target() -> NSRect {
        let rows = min(model.items.count, Layout.maxRows)
        let h = Layout.header + (rows > 0 ? CGFloat(rows) * Layout.row + Layout.pad * 2 + 1 : 0)
        return NSRect(x: originX, y: topY - h, width: Layout.width, height: h)
    }

    func fit() {
        guard isVisible else { return }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.14
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().setFrame(target(), display: true)
        }
    }
}

/// Campo de texto nativo: setas, ↵, ⌘↵, esc e ⌘⌫ vão pro modelo.
final class QueryTextField: NSTextField, NSTextFieldDelegate {
    weak var model: SearchModel?

    init() {
        super.init(frame: .zero)
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        font = .systemFont(ofSize: 13.5, weight: .medium)
        cell?.usesSingleLineMode = true
        cell?.lineBreakMode = .byTruncatingTail
        delegate = self
    }
    required init?(coder: NSCoder) { fatalError() }

    func controlTextDidChange(_ obj: Notification) {
        MainActor.assumeIsolated { model?.query = stringValue }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        MainActor.assumeIsolated {
            guard let m = model else { return false }
            let cmd = NSApp.currentEvent?.modifierFlags.contains(.command) ?? false
            switch sel {
            case #selector(moveUp(_:)): m.move(-1)
            case #selector(moveDown(_:)): m.move(1)
            case #selector(insertTab(_:)): m.move(1)
            case #selector(insertBacktab(_:)): m.move(-1)
            case #selector(insertNewline(_:)): m.run(alt: cmd)
            case #selector(cancelOperation(_:)):
                if m.mode == .search && m.killFilter != nil { m.query = ""; stringValue = "" }
                else { m.panel?.hide() }
            case #selector(deleteToBeginningOfLine(_:)):
                if m.mode == .clipboard { m.deleteSelected() } else { return false }
            default: return false
            }
            return true
        }
    }
}

struct QueryField: NSViewRepresentable {
    @ObservedObject var model: SearchModel
    let field: QueryTextField
    func makeNSView(context: Context) -> QueryTextField { field }
    func updateNSView(_ v: QueryTextField, context: Context) {
        v.placeholderString = model.placeholder
        if v.stringValue != model.query { v.stringValue = model.query }
    }
}

struct SearchView: View {
    @ObservedObject var model: SearchModel
    let field: QueryTextField

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: model.symbol)
                    .font(.system(size: Layout.f(12), weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: Layout.f(16))
                QueryField(model: model, field: field)
                if model.mode == .clipboard {
                    Text("⌘⌫ apaga").font(.system(size: Layout.f(10))).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, Layout.f(12))
            .frame(height: Layout.header)

            if !model.items.isEmpty {
                Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1).padding(.horizontal, 14)
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(Array(model.items.enumerated()), id: \.element.id) { i, item in
                                Row(item: item, selected: i == model.selected)
                                    .id(item.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture { model.selected = i; model.run() }
                            }
                        }
                        .padding(Layout.pad)
                    }
                    .onChange(of: model.selected) { _, s in
                        if model.items.indices.contains(s) { proxy.scrollTo(model.items[s].id) }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
        .modifier(Glass())
    }
}

struct Glass: ViewModifier {
    var radius: CGFloat? = nil
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius ?? Layout.radius, style: .continuous)
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(VisualEffect().clipShape(shape))
        }
    }
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow; v.blendingMode = .behindWindow; v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

struct Row: View {
    let item: Item
    let selected: Bool

    var body: some View {
        HStack(spacing: 8) {
            icon.frame(width: Layout.f(18), height: Layout.f(18))
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).font(.system(size: Layout.f(12), weight: .medium)).lineLimit(1)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle).font(.system(size: Layout.f(9.5))).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if selected && !item.hint.isEmpty {
                Text(item.hint).font(.system(size: Layout.f(9.5))).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, Layout.f(7))
        .frame(height: Layout.row)
        .background(
            RoundedRectangle(cornerRadius: Layout.f(10), style: .continuous)
                .fill(selected ? Color.primary.opacity(0.11) : .clear)
        )
    }

    @ViewBuilder var icon: some View {
        switch item.icon {
        case .file(let p): Image(nsImage: IconCache.file(p)).resizable().interpolation(.high)
        case .image(let img):
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                .frame(width: Layout.f(18), height: Layout.f(18)).clipShape(RoundedRectangle(cornerRadius: Layout.f(4), style: .continuous))
        case .symbol(let s):
            Image(systemName: s).font(.system(size: Layout.f(9.5), weight: .semibold))
                .frame(width: Layout.f(18), height: Layout.f(18))
                .background(RoundedRectangle(cornerRadius: Layout.f(5.5), style: .continuous).fill(Color.primary.opacity(0.08)))
        }
    }
}
