// SPDX-License-Identifier: GPL-3.0-or-later
// Fork (Mochi): two quick three-finger swipes down, anywhere, open the
// island's notifications (and close them when they already show).
//
// macOS keeps three-finger swipes for itself, so NSEvent never sees them;
// the raw contact frames from MultitouchSupport do. Off with
// `defaults write com.vorssaint.utils.dev forkTripleSwipeNotifications -bool false`.

import AppKit

final class NotchSwipeShortcut: @unchecked Sendable {
    static let shared = NotchSwipeShortcut()
    static let defaultsKey = "forkTripleSwipeNotifications"

    /// How far down (in pad heights) the fingers travel for one swipe.
    private static let swipeDistance: Float = 0.10
    /// The second swipe has to start this soon after the first one ends.
    private static let pairWindow: TimeInterval = 0.7

    private let lock = NSLock()
    private var devices: CFArray?
    private var trackingStartY: Float?
    private var swipedThisTouch = false
    private var firstSwipeEnd: TimeInterval?
    private var lastFire: TimeInterval = 0

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.defaultsKey) as? Bool ?? true
    }

    func start() {
        guard isEnabled, devices == nil, SwipeTouch.available, let list = SwipeTouch.deviceList() else { return }
        devices = list
        for index in 0..<CFArrayGetCount(list) {
            guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
            let pointer = UnsafeMutableRawPointer(mutating: device)
            SwipeTouch.register(pointer, swipeShortcutContactCallback)
            SwipeTouch.start(pointer)
        }
    }

    /// Wake can hand out new device refs; start again from a fresh list.
    func restart() {
        if let list = devices {
            for index in 0..<CFArrayGetCount(list) {
                guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
                SwipeTouch.unregister(UnsafeMutableRawPointer(mutating: device), swipeShortcutContactCallback)
            }
        }
        devices = nil
        start()
    }

    fileprivate func frame(count: Int, touches: UnsafeMutableRawPointer?) {
        let now = ProcessInfo.processInfo.systemUptime
        var fire = false
        lock.lock()
        if count == 3, let y = SwipeTouch.centroidY(touches: touches, count: count) {
            if trackingStartY == nil {
                trackingStartY = y
                swipedThisTouch = false
            } else if let start = trackingStartY, !swipedThisTouch, start - y >= Self.swipeDistance {
                // The pad's y grows away from the person: down is a falling y.
                swipedThisTouch = true
                if let first = firstSwipeEnd, now - first <= Self.pairWindow, now - lastFire > 1 {
                    firstSwipeEnd = nil
                    lastFire = now
                    fire = true
                }
            }
        } else if count == 0 || count < 3 {
            if trackingStartY != nil {
                if swipedThisTouch, now - lastFire > 0.3 { firstSwipeEnd = now }
                trackingStartY = nil
                swipedThisTouch = false
            }
            if let first = firstSwipeEnd, now - first > Self.pairWindow { firstSwipeEnd = nil }
        } else {
            // Four or more fingers: some other gesture.
            trackingStartY = nil
            swipedThisTouch = false
            firstSwipeEnd = nil
        }
        lock.unlock()
        guard fire else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { NotchService.shared.toggleNotificationsFromSwipe() }
        }
    }
}

private func swipeShortcutContactCallback(_ device: UnsafeMutableRawPointer?,
                                          _ touches: UnsafeMutableRawPointer?,
                                          _ count: Int32,
                                          _ timestamp: Double,
                                          _ frame: Int32) -> Int32 {
    NotchSwipeShortcut.shared.frame(count: Int(count), touches: touches)
    return 0
}

/// The same dlopen bridge the middle click uses, kept separate so either one
/// can come and go without touching the other's callback.
private enum SwipeTouch {
    typealias ContactCallback = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32
    ) -> Int32
    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias RegisterFn = @convention(c) (UnsafeMutableRawPointer, ContactCallback?) -> Void
    private typealias StartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void

    private static let handle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private static let createListFn: CreateListFn? = symbol("MTDeviceCreateList")
    private static let registerFn: RegisterFn? = symbol("MTRegisterContactFrameCallback")
    private static let unregisterFn: RegisterFn? = symbol("MTUnregisterContactFrameCallback")
    private static let startFn: StartFn? = symbol("MTDeviceStart")

    static var available: Bool { createListFn != nil && registerFn != nil && startFn != nil }

    static func deviceList() -> CFArray? {
        guard let list = createListFn?()?.takeRetainedValue(), CFArrayGetCount(list) > 0 else { return nil }
        return list
    }

    static func register(_ device: UnsafeMutableRawPointer, _ callback: ContactCallback) { registerFn?(device, callback) }
    static func unregister(_ device: UnsafeMutableRawPointer, _ callback: ContactCallback) { unregisterFn?(device, callback) }
    static func start(_ device: UnsafeMutableRawPointer) { startFn?(device, 0) }

    /// Mean normalized y of the touches (96-byte records, y float at 36).
    static func centroidY(touches: UnsafeMutableRawPointer?, count: Int) -> Float? {
        guard let touches, count > 0 else { return nil }
        var sum: Float = 0
        for index in 0..<count {
            let y = touches.advanced(by: index * 96).loadUnaligned(fromByteOffset: 36, as: Float.self)
            guard y.isFinite, y >= -0.2, y <= 1.2 else { return nil }
            sum += y
        }
        return sum / Float(count)
    }

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle, let raw = dlsym(handle, name) else { return nil }
        return unsafeBitCast(raw, to: T.self)
    }
}
