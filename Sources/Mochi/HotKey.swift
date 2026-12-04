import AppKit
import Carbon

/// Atalho global via Carbon (não precisa de permissão de Acessibilidade).
final class HotKey {
    nonisolated(unsafe) private static var handlers: [UInt32: () -> Void] = [:]
    nonisolated(unsafe) private static var installed = false
    nonisolated(unsafe) private static var nextID: UInt32 = 1
    private var ref: EventHotKeyRef?

    init(keyCode: UInt32, modifiers: Int, action: @escaping () -> Void) {
        HotKey.install()
        let id = HotKey.nextID
        HotKey.nextID += 1
        HotKey.handlers[id] = action
        let hkID = EventHotKeyID(signature: OSType(0x4D4F4348), id: id) // 'MOCH'
        let status = RegisterEventHotKey(keyCode, UInt32(modifiers), hkID, GetApplicationEventTarget(), 0, &ref)
        if status != noErr { NSLog("Mochi: atalho \(keyCode) não registrou (\(status)), outro app está usando?") }
    }

    deinit { if let ref { UnregisterEventHotKey(ref) } }

    private static func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { HotKey.handlers[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
