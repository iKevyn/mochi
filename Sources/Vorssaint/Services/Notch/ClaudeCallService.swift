// SPDX-License-Identifier: GPL-3.0-or-later
// Fork (Mochi): Claude Code sessions calling for Kevyn. The hook binary
// (Tools/fork/mochi-claude.swift → ~/.claude/hooks/mochi-claude) posts
// dev.kevyn.mochi.claude on PermissionRequest/Notification (attention),
// Stop (done), UserPromptSubmit/PostToolUse (working) and SessionEnd (end).
// While any session waits, the resting island shows the Claude critter
// jumping and shouting; a click brings that terminal tab forward.
// Off: defaults write com.vorssaint.utils.dev forkClaudeCall -bool false

import AppKit
import Combine

struct ClaudeCall: Equatable, Identifiable {
    enum Kind: String { case attention, done }
    let id: String          // session id
    var project: String
    var kind: Kind
    var tab: String
    var app: String
    var since: Date
}

enum ClaudeCallSupport {
    static let orange = (r: 0.851, g: 0.467, b: 0.341) // #D97757

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: "forkClaudeCall") as? Bool ?? false
    }

    /// "my-project" → the text beside the critter.
    static func reading(_ call: ClaudeCall, others: Int) -> String {
        let verb = call.kind == .attention ? "te chamando" : "terminou"
        return others > 0 ? "Claude \(verb) +\(others)" : "Claude \(verb)"
    }
}

final class ClaudeCallService: ObservableObject {
    static let shared = ClaudeCallService()

    /// Newest first.
    @Published private(set) var calls: [ClaudeCall] = []
    var current: ClaudeCall? { calls.first }

    private var observer: NSObjectProtocol?
    private var expiry: Timer?

    func start() {
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("dev.kevyn.mochi.claude"), object: nil, queue: .main) { note in
            let text = note.object as? String
            ClaudeCallService.shared.receive(text)
        }
        // A finished session nobody came back to stops shouting after a while.
        expiry = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            ClaudeCallService.shared.expire()
        }
    }

    func stop() {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
        observer = nil
        expiry?.invalidate(); expiry = nil
        calls = []
    }

    private func receive(_ text: String?) {
        guard let data = text?.data(using: .utf8),
              let p = (try? JSONSerialization.jsonObject(with: data)) as? [String: String],
              let event = p["event"], let session = p["session"] else { return }
        var next = calls.filter { $0.id != session }
        switch event {
        case "attention":
            // "done" (Claude terminou) no longer shows: Kevyn found it noisy (2026-11-24).
            next.insert(ClaudeCall(id: session, project: p["project"] ?? "Claude",
                                   kind: .attention,
                                   tab: p["tab"] ?? "", app: p["app"] ?? "", since: Date()), at: 0)
        default: break // working / end: that session no longer calls
        }
        if next != calls { calls = next }
    }

    private func expire() {
        let now = Date()
        let kept = calls.filter { $0.kind == .attention || now.timeIntervalSince($0.since) < 20 * 60 }
        if kept != calls { calls = kept }
    }

    /// Brings the calling terminal forward and stops that call.
    func answer() {
        guard let call = current else { return }
        calls.removeFirst()
        if !call.tab.isEmpty {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("dev.kevyn.dashi.focusTab"), object: call.tab, userInfo: nil, deliverImmediately: true)
        }
        let bundle = call.app.isEmpty ? (call.tab.isEmpty ? "" : "dev.kevyn.dashi") : call.app
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first {
            app.activate()
        }
    }
}
