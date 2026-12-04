import AppKit
import SQLite3
import SwiftUI

/// Notificações do Mac dentro do Mochi: lê o banco do Central de Notificações (precisa de Acesso Total ao Disco)
/// e mostra uma pílula de vidro no topo, no mesmo lugar do Spotlight.
@MainActor
final class Notices: ObservableObject {
    static let shared = Notices()

    struct Notice: Identifiable, Equatable {
        let id: Int64
        let bundle: String
        let appPath: String?
        let appName: String
        let title: String
        let subtitle: String
        let body: String
    }

    @Published var current: Notice?
    @Published var hovering = false { didSet { if !hovering { scheduleHide() } } }
    private var panel: NoticePanel?
    private var lastID: Int64 = -1
    private var hideWork: DispatchWorkItem?
    weak var searchPanel: SearchPanel?

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "notificacoes") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "notificacoes")
            if newValue { Banners.enforce() } else { Banners.restore() }
        }
    }

    private let dbPath = NSHomeDirectory() + "/Library/Group Containers/group.com.apple.usernoted/db2/db"

    static func debug(_ msg: String) {
        let url = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/Mochi/avisos.log")
        let line = "\(Date()) \(msg)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(to: url, atomically: true, encoding: .utf8) }
    }

    func start() {
        panel = NoticePanel(notices: self)
        lastID = query("select max(rec_id) from record").first.flatMap { $0.0 } ?? -1
        Notices.debug("start lastID=\(lastID) legivel=\(FileManager.default.isReadableFile(atPath: dbPath))")
        if Self.enabled { Banners.enforce() }
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            if Notices.enabled { Banners.enforce() }
        }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { Notices.shared.poll() }
        }
    }

    var canRead: Bool { FileManager.default.isReadableFile(atPath: dbPath) && lastID >= 0 }

    private func poll() {
        guard Self.enabled else { return }
        if lastID < 0 {   // ainda sem Acesso Total ao Disco: começa do que já existe quando liberar
            lastID = query("select max(rec_id) from record").first.flatMap { $0.0 } ?? -1
            return
        }
        let rows = query("select r.rec_id, r.data from record r where r.rec_id > \(lastID) order by r.rec_id")
        for (id, data) in rows {
            guard let id else { continue }
            lastID = max(lastID, id)
            guard let data, let n = parse(id: id, data) else { continue }
            show(n)
        }
    }

    private func parse(id: Int64, _ data: Data) -> Notice? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let req = plist["req"] as? [String: Any] else { return nil }
        let bundle = (plist["app"] as? String) ?? ""
        if bundle.lowercased() == "dev.kevyn.mochi" { return nil }
        let title = req["titl"] as? String ?? ""
        let sub = req["subt"] as? String ?? ""
        let body = req["body"] as? String ?? ""
        if title.isEmpty && body.isEmpty { return nil }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
        let name = url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundle
        return Notice(id: id, bundle: bundle, appPath: url?.path, appName: name, title: title, subtitle: sub, body: body)
    }

    private func show(_ n: Notice) {
        // com o Spotlight aberto, espera ele fechar
        if searchPanel?.isVisible == true {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.show(n) }
            return
        }
        current = n
        panel?.present()
        scheduleHide()
    }

    func scheduleHide() {
        hideWork?.cancel()
        guard let n = current else { return }
        let len = n.title.count + n.subtitle.count + n.body.count
        let secs = min(9, 4.5 + Double(len) / 40)
        let w = DispatchWorkItem { [weak self] in
            guard let self, !self.hovering else { return }
            self.dismiss()
        }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + secs, execute: w)
    }

    func dismiss() {
        hideWork?.cancel()
        panel?.retract { [weak self] in self?.current = nil }
    }

    func open() {
        guard let n = current else { return }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: n.bundle).first {
            app.activate()
        } else if let p = n.appPath {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: p), configuration: NSWorkspace.OpenConfiguration())
        }
        dismiss()
    }

    private func query(_ sql: String) -> [(Int64?, Data?)] {
        var db: OpaquePointer?
        guard sqlite3_open_v2("file:" + dbPath + "?mode=ro", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            sqlite3_close(db); return []
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 200)
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(st) }
        var out: [(Int64?, Data?)] = []
        while sqlite3_step(st) == SQLITE_ROW {
            let id: Int64? = sqlite3_column_type(st, 0) == SQLITE_NULL ? nil : sqlite3_column_int64(st, 0)
            var data: Data?
            if sqlite3_column_count(st) > 1, let b = sqlite3_column_blob(st, 1) {
                data = Data(bytes: b, count: Int(sqlite3_column_bytes(st, 1)))
            }
            out.append((id, data))
        }
        return out
    }
}

final class ClickHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class NoticePanel: NSPanel {
    private let width: CGFloat = 380
    private var topY: CGFloat = 0, midX: CGFloat = 0

    init(notices: Notices) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 380, height: 60),
                   styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        let host = ClickHostingView(rootView: NoticeView(notices: notices))
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { false }

    private func height() -> CGFloat {
        guard let n = Notices.shared.current else { return 52 }
        let text = n.body.isEmpty ? n.subtitle : n.body
        let lines = min(3, max(1, Int(ceil(Double(text.count) / 48))))
        return 34 + (n.subtitle.isEmpty || n.body.isEmpty ? 0 : 14) + CGFloat(lines) * 14 + 4
    }

    func present() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0]
        topY = screen.frame.maxY - Layout.topGap
        midX = screen.frame.midX
        let h = height()
        let final = NSRect(x: midX - width / 2, y: topY - h, width: width, height: h)
        if !isVisible {
            setFrame(NSRect(x: midX - 60, y: topY - 22, width: 120, height: 22), display: false)
            alphaValue = 0
            orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.24
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.25, 0.4, 1)
            animator().setFrame(final, display: true)
            animator().alphaValue = 1
        }
    }

    func retract(_ done: @escaping () -> Void) {
        guard isVisible else { done(); return }
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.18
            c.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().setFrame(NSRect(x: midX - 60, y: topY - 22, width: 120, height: 22), display: true)
            animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated { self.orderOut(nil); done() }
        })
    }
}

struct NoticeView: View {
    @ObservedObject var notices: Notices

    var body: some View {
        Group {
            if let n = notices.current {
                HStack(alignment: .top, spacing: 10) {
                    Group {
                        if let p = n.appPath { Image(nsImage: IconCache.file(p)).resizable().interpolation(.high) }
                        else { Image(systemName: "bell.fill").font(.system(size: 13)) }
                    }
                    .frame(width: 24, height: 24)
                    .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(n.title.isEmpty ? n.appName : n.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(n.appName).font(.system(size: 9.5)).foregroundStyle(.tertiary).lineLimit(1)
                        }
                        if !n.subtitle.isEmpty {
                            Text(n.subtitle).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if !n.body.isEmpty {
                            Text(n.body).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture { notices.open() }
                .onHover { notices.hovering = $0 }
            } else {
                Color.clear
            }
        }
        .clipped()
        .modifier(Glass())
    }
}
