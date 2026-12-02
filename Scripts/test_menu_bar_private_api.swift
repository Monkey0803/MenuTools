// 菜单栏图标整理的私有接口独立验证脚本（macOS 27）。
//
// 用法：
//   swift Scripts/test_menu_bar_private_api.swift                # 仅检查私有接口是否可用
//   swift Scripts/test_menu_bar_private_api.swift --dump-items    # 读取各进程的菜单栏图标（需辅助功能）
//   swift Scripts/test_menu_bar_private_api.swift --native-states # 读取系统开关（需完整磁盘访问）
//   swift Scripts/test_menu_bar_private_api.swift --toggle-native <bundleID> on|off
//
// 注意：用 `swift` 运行时，TCC 身份是**运行它的终端**，不是 MenuTools.app。
// 因此辅助功能/完整磁盘访问要授予终端；App 内的验证请用设置页的诊断信息。
// --toggle-native 会真正修改系统开关，脚本结束前会把改动写回原来的值。

import AppKit
import ApplicationServices

let frameworkPath = "/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore"

func checkAvailability() -> Bool {
    let handle = dlopen(frameworkPath, RTLD_NOW)
    print("dlopen MenuBarClientCore: \(handle != nil)")
    let configure = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
    let activate = NSSelectorFromString("activateWithConfiguration:completionHandler:")
    let invalidate = NSSelectorFromString("invalidate")
    let configuration = NSClassFromString("MBAssessmentModeConfiguration")
    let assertion = NSClassFromString("MBAssessmentModeAssertion")
    print("MBAssessmentModeConfiguration: \(configuration != nil)")
    print("MBAssessmentModeAssertion: \(assertion != nil)")
    if let configuration {
        print("configuration 支持初始化选择器: \(configuration.instancesRespond(to: configure))")
    }
    if let assertion {
        print("assertion 支持 activate/invalidate: \(assertion.instancesRespond(to: activate)) / \(assertion.instancesRespond(to: invalidate))")
    }
    let coreFoundation = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_NOW)
    print("CFPreferences with-container 符号: "
        + "\(dlsym(coreFoundation, "_CFPreferencesCopyValueWithContainer") != nil) / "
        + "\(dlsym(coreFoundation, "_CFPreferencesSetValueWithContainer") != nil) / "
        + "\(dlsym(coreFoundation, "_CFPreferencesSynchronizeWithContainer") != nil)")
    print("辅助功能权限: \(AXIsProcessTrusted())")
    return handle != nil && configuration != nil && assertion != nil
}

func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
    var value: AnyObject?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value as? T
}

func itemFrames(of pid: pid_t) -> [CGRect] {
    let element = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(element, 0.2)
    guard let bar: AXUIElement = attribute(element, "AXExtrasMenuBar"),
          let children: [AXUIElement] = attribute(bar, kAXChildrenAttribute) else { return [] }
    return children.map { child in
        guard let position: AXValue = attribute(child, kAXPositionAttribute),
              let size: AXValue = attribute(child, kAXSizeAttribute) else { return .zero }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position, .cgPoint, &origin)
        AXValueGetValue(size, .cgSize, &extent)
        return CGRect(origin: origin, size: extent)
    }
}

func dumpItems() {
    let apps = NSWorkspace.shared.runningApplications.filter {
        $0.bundleIdentifier != nil && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
    }
    var total = 0
    for app in apps.sorted(by: { ($0.bundleIdentifier ?? "") < ($1.bundleIdentifier ?? "") }) {
        guard let bundleID = app.bundleIdentifier else { continue }
        let frames = itemFrames(of: app.processIdentifier).filter { $0.width > 0 }
        guard !frames.isEmpty else { continue }
        total += frames.count
        let detail = frames.map { "\(Int($0.minX))x\(Int($0.width))" }.joined(separator: " ")
        print("\(bundleID)  icons=\(frames.count)  frames=\(detail)")
    }
    print("总计 \(total) 个菜单栏图标")
}

// MARK: 系统开关（trackedApplications）

typealias CopyWithContainer = @convention(c) (
    CFString, CFString, CFString, CFString, CFString
) -> Unmanaged<CFPropertyList>?
typealias SetWithContainer = @convention(c) (
    CFString, CFPropertyList?, CFString, CFString, CFString, CFString
) -> Void
typealias SynchronizeWithContainer = @convention(c) (
    CFString, CFString, CFString, CFString
) -> Bool

let coreFoundationHandle = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_NOW)
let copyCall: CopyWithContainer? = {
    guard let symbol = dlsym(coreFoundationHandle, "_CFPreferencesCopyValueWithContainer") else { return nil }
    return unsafeBitCast(symbol, to: CopyWithContainer.self)
}()
let setCall: SetWithContainer? = {
    guard let symbol = dlsym(coreFoundationHandle, "_CFPreferencesSetValueWithContainer") else { return nil }
    return unsafeBitCast(symbol, to: SetWithContainer.self)
}()
let syncCall: SynchronizeWithContainer? = {
    guard let symbol = dlsym(coreFoundationHandle, "_CFPreferencesSynchronizeWithContainer") else { return nil }
    return unsafeBitCast(symbol, to: SynchronizeWithContainer.self)
}()

let preferenceKey = "trackedApplications" as CFString
let applicationID = "group.com.apple.controlcenter" as CFString
let container = (NSHomeDirectory() + "/Library/Group Containers/group.com.apple.controlcenter") as CFString

func readTracked() -> [Any]? {
    guard let copyCall,
          let value = copyCall(
              preferenceKey, applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container
          )?.takeRetainedValue(),
          let data = value as? Data else { return nil }
    return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any]
}

func writeTracked(_ array: [Any]) -> Bool {
    guard let setCall, let syncCall,
          let data = try? PropertyListSerialization.data(fromPropertyList: array, format: .binary, options: 0)
    else { return false }
    setCall(preferenceKey, data as CFData, applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container)
    return syncCall(applicationID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost, container)
}

func bundleID(ofKey key: Any) -> String? {
    guard let key = key as? [String: Any],
          let bundle = key["bundle"] as? [String: Any] else { return nil }
    return bundle["_0"] as? String
}

func printNativeStates() {
    guard let array = readTracked() else {
        print("读取失败：需要为当前终端授予「完整磁盘访问」（系统设置 → 隐私与安全性）")
        return
    }
    print("trackedApplications 共 \(array.count / 2) 个条目")
    for index in stride(from: 0, to: max(array.count - 1, 0), by: 2) {
        let id = bundleID(ofKey: array[index]) ?? "(非 bundle 项)"
        let allowed = (array[index + 1] as? [String: Any])?["isAllowed"] as? Bool
        print("  \(id) isAllowed=\(allowed.map { String($0) } ?? "nil")")
    }
}

/// 显式切换一个 App 的系统开关，结束后恢复原值。
func toggleNative(bundleID target: String, allowed: Bool) {
    guard var array = readTracked() else {
        print("读取失败：需要为当前终端授予「完整磁盘访问」")
        return
    }
    var original: Bool?
    for index in stride(from: 0, to: max(array.count - 1, 0), by: 2) {
        guard bundleID(ofKey: array[index]) == target,
              var value = array[index + 1] as? [String: Any],
              let current = value["isAllowed"] as? Bool else { continue }
        original = original ?? current
        value["isAllowed"] = allowed
        array[index + 1] = value
    }
    guard original != nil else {
        print("系统开关里没有 \(target)")
        return
    }
    print("写入 \(target) isAllowed=\(allowed)：\(writeTracked(array))")
    Thread.sleep(forTimeInterval: 1.5)
    if let original {
        var restore = array
        for index in stride(from: 0, to: max(restore.count - 1, 0), by: 2) {
            guard bundleID(ofKey: restore[index]) == target,
                  var value = restore[index + 1] as? [String: Any] else { continue }
            value["isAllowed"] = original
            restore[index + 1] = value
        }
        print("恢复 \(target) isAllowed=\(original)：\(writeTracked(restore))")
    }
}

// MARK: 入口

let arguments = CommandLine.arguments
let available = checkAvailability()
if available, arguments.contains("--dump-items") {
    dumpItems()
} else if available, arguments.contains("--native-states") {
    printNativeStates()
} else if available,
          let index = arguments.firstIndex(of: "--toggle-native"),
          arguments.count > index + 2,
          let allowed = ["on": true, "off": false][arguments[index + 2].lowercased()] {
    toggleNative(bundleID: arguments[index + 1], allowed: allowed)
}
