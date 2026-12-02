import AppKit
import Carbon.HIToolbox

/// 菜单栏整理的全局快捷键。
///
/// 用 Carbon 注册（不需要额外权限，也不会被别的 App 的普通键盘监听吃掉）；
/// 默认 `⌃⌥⌘B`，与上游 Bar27 一致。注册失败（被别的 App 占用）时上报给设置页，
/// 而不是静默失效。暂不支持用户自定义，见 README 的已知限制。
@MainActor
final class MenuBarToggleHotKey {
    static let defaultShortcut = GlobalShortcut(
        keyCode: 11, // B
        modifiers: NSEvent.ModifierFlags([.control, .option, .command]).rawValue
    )

    private static let signature = OSType(0x4D54_4248) // "MTBH"

    private let action: () -> Void
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?

    private(set) var isRegistered = false
    private(set) var lastStatus: OSStatus = noErr

    init(action: @escaping () -> Void) {
        self.action = action
    }

    /// 注册失败返回 false，`lastStatus` 里是 Carbon 的错误码。
    @discardableResult
    func start() -> Bool {
        guard !isRegistered else { return true }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)
        )
        let installed = InstallEventHandler(
            GetEventDispatcherTarget(),
            menuBarToggleHotKeyHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
        guard installed == noErr else {
            lastStatus = installed
            NSLog("[MenuBarOrganizer] hot key handler install failed: %d", installed)
            return false
        }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: 1)
        let status = RegisterEventHotKey(
            UInt32(Self.defaultShortcut.keyCode),
            ShortcutModifierMapper.carbonModifiers(for: Self.defaultShortcut),
            hotKeyID,
            GetEventDispatcherTarget(),
            OptionBits(kEventHotKeyExclusive),
            &hotKeyRef
        )
        lastStatus = status
        guard status == noErr else {
            if let eventHandler { RemoveEventHandler(eventHandler) }
            eventHandler = nil
            NSLog("[MenuBarOrganizer] hot key registration failed: %d", status)
            return false
        }
        isRegistered = true
        return true
    }

    func stop() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
        hotKeyRef = nil
        eventHandler = nil
        isRegistered = false
    }

    fileprivate func trigger() {
        action()
    }
}

private func menuBarToggleHotKeyHandler(
    _ callRef: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData else { return OSStatus(eventNotHandledErr) }
    let hotKey = Unmanaged<MenuBarToggleHotKey>.fromOpaque(userData).takeUnretainedValue()
    DispatchQueue.main.async {
        MainActor.assumeIsolated { hotKey.trigger() }
    }
    return noErr
}
