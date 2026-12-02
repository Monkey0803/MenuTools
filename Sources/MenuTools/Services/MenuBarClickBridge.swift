//  断言生效期间把系统图标上的点击「接过来、临时撤断言、再重放」。
//  逻辑移植自 Bar27（GPLv3）的 ClickBridge，上游改编自 Ice PR #995 的 HIDEventManager（GPLv3）。
//
//  为什么必须放在独立线程：事件 tap 的回调运行在主线程会让每次点击都等 App，
//  一旦超时 macOS 会禁用 tap，被我们按住不放的点击就会变成拖拽。回调里只读锁保护的状态。

import AppKit
import CoreGraphics

final class MenuBarClickBridge: @unchecked Sendable {
    struct Shared {
        var assertionActive = false
        var systemFrames: [CGRect] = []
        var heldPressNumber: Int64?
        var heldUntil: ContinuousClock.Instant?
    }

    /// 重放的事件带这个标记，tap 遇到它直接放行，避免自己转发自己。
    static let replayMarker: Int64 = 0x4D54_4242 // "MTBB"

    private let lock = NSLock()
    private var shared = Shared()
    private let onBridge: @Sendable (CGPoint) -> Void

    private let stateLock = NSLock()
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var thread: Thread?

    init(onBridge: @escaping @Sendable (CGPoint) -> Void) {
        self.onBridge = onBridge
    }

    var isRunning: Bool {
        stateLock.withLock { tap != nil }
    }

    func setAssertionActive(_ active: Bool) {
        lock.withLock { shared.assertionActive = active }
    }

    func setSystemFrames(_ frames: [CGRect]) {
        lock.withLock { shared.systemFrames = frames }
    }

    func start() {
        guard stateLock.withLock({ tap == nil }) else { return }
        let mask = (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let bridge = Unmanaged<MenuBarClickBridge>.fromOpaque(refcon).takeUnretainedValue()
                return bridge.handle(type: type, event: event)
            },
            userInfo: refcon
        ) else {
            NSLog("[MenuBarOrganizer] cannot create click-bridge tap (accessibility permission?)")
            return
        }

        let thread = Thread { [weak self] in
            guard let self else { return }
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            let loop = CFRunLoopGetCurrent()
            self.stateLock.withLock { self.runLoop = loop }
            CFRunLoopAddSource(loop, source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.name = "com.qoder.menutools.menu-bar-click-bridge"
        thread.qualityOfService = .userInteractive
        stateLock.withLock {
            tap = port
            self.thread = thread
        }
        thread.start()
        NSLog("[MenuBarOrganizer] click bridge started")
    }

    func stop() {
        let state = stateLock.withLock { (tap, runLoop) }
        stateLock.withLock {
            tap = nil
            runLoop = nil
            thread = nil
        }
        if let port = state.0 {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let loop = state.1 {
            CFRunLoopStop(loop)
            CFRunLoopWakeUp(loop)
        }
        lock.withLock {
            shared.heldPressNumber = nil
            shared.heldUntil = nil
            shared.assertionActive = false
        }
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // 系统因为超时或安全输入禁用了 tap：立刻重开，否则后续点击全都会被吞。
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let tap = stateLock.withLock { self.tap }
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        guard event.getIntegerValueField(.eventSourceUserData) != Self.replayMarker else {
            return Unmanaged.passUnretained(event)
        }
        let number = event.getIntegerValueField(.mouseEventNumber)

        if type == .leftMouseUp {
            // 只吞「自己按住的那个」释放事件；吞别的会让按钮卡在按下状态，下一次移动变成拖拽。
            let swallow = lock.withLock { () -> Bool in
                guard let until = shared.heldUntil,
                      ContinuousClock.now < until,
                      shared.heldPressNumber == number else {
                    if let until = shared.heldUntil, ContinuousClock.now >= until {
                        shared.heldUntil = nil
                        shared.heldPressNumber = nil
                    }
                    return false
                }
                shared.heldUntil = nil
                shared.heldPressNumber = nil
                return true
            }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }

        let location = event.location
        let shouldBridge = lock.withLock { () -> Bool in
            guard MenuBarClickBridgeRule.shouldBridge(
                click: location,
                systemItemFrames: shared.systemFrames,
                assertionActive: shared.assertionActive
            ) else { return false }
            shared.heldPressNumber = number
            shared.heldUntil = .now + .seconds(1)
            return true
        }
        guard shouldBridge else { return Unmanaged.passUnretained(event) }
        onBridge(location)
        return nil
    }

    /// 重放一次左键按下 + 抬起。
    static func replayClick(at location: CGPoint) {
        let source = CGEventSource(stateID: .hidSystemState)
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            guard let event = CGEvent(
                mouseEventSource: source,
                mouseType: type,
                mouseCursorPosition: location,
                mouseButton: .left
            ) else { continue }
            event.setIntegerValueField(.eventSourceUserData, value: replayMarker)
            event.post(tap: .cghidEventTap)
        }
    }
}
