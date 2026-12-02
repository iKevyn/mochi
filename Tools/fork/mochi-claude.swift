// Mochi: Claude Code hook → island. Usage in a hook: mochi-claude <attention|done|working|end>
// Reads the hook JSON from stdin (session_id, cwd, message) and posts the
// distributed notification dev.kevyn.mochi.claude with a JSON string object:
// {"event","session","project","message","tab","app"}.
// Build: swiftc -O Tools/fork/mochi-claude.swift -o ~/.claude/hooks/mochi-claude
import Foundation

let event = CommandLine.arguments.dropFirst().first ?? "attention"
let input = FileHandle.standardInput.readDataToEndOfFile()
let hook = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] ?? [:]
let env = ProcessInfo.processInfo.environment
let cwd = hook["cwd"] as? String ?? env["PWD"] ?? ""
var payload: [String: String] = [
    "event": event,
    "session": hook["session_id"] as? String ?? cwd,
    "project": URL(fileURLWithPath: cwd).lastPathComponent,
    "message": hook["message"] as? String ?? "",
    "tab": env["DASHI_TAB"] ?? "",
    "app": env["__CFBundleIdentifier"] ?? "",
]
if payload["project"]?.isEmpty != false { payload["project"] = "Claude" }
if let data = try? JSONSerialization.data(withJSONObject: payload),
   let text = String(data: data, encoding: .utf8) {
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("dev.kevyn.mochi.claude"), object: text, userInfo: nil, deliverImmediately: true)
}
print("{}")
