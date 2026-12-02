import AppKit
import ApplicationServices
import Darwin

/// macOS 没有公开的第三方窗口跨桌面 API。动态加载 SkyLight，能力缺失时明确报错。
@MainActor
enum WindowSpaceController {
    private typealias Connection = @convention(c) () -> Int32
    private typealias WindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<UInt32>) -> AXError
    private typealias CopyDisplay = @convention(c) (Int32, UInt32) -> Unmanaged<CFString>?
    private typealias CopySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopyWindowSpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias MoveWindows = @convention(c) (Int32, CFArray, UInt64) -> Void

    static func move(window: AXUIElement, offset: Int) throws {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let appServices = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY) else {
            throw unsupported()
        }
        defer { dlclose(skyLight); dlclose(appServices) }
        guard let connectionSymbol = dlsym(skyLight, "SLSMainConnectionID"),
              let windowSymbol = dlsym(appServices, "_AXUIElementGetWindow"),
              let displaySymbol = dlsym(skyLight, "SLSCopyManagedDisplayForWindow"),
              let spacesSymbol = dlsym(skyLight, "SLSCopyManagedDisplaySpaces"),
              let windowSpacesSymbol = dlsym(skyLight, "SLSCopySpacesForWindows"),
              let moveSymbol = dlsym(skyLight, "SLSMoveWindowsToManagedSpace") else {
            throw unsupported()
        }
        let connection = unsafeBitCast(connectionSymbol, to: Connection.self)()
        var id: UInt32 = 0
        guard unsafeBitCast(windowSymbol, to: WindowID.self)(window, &id) == .success,
              id != 0,
              let display = unsafeBitCast(displaySymbol, to: CopyDisplay.self)(connection, id)?.takeRetainedValue() as String?,
              let managed = unsafeBitCast(spacesSymbol, to: CopySpaces.self)(connection)?.takeRetainedValue() as? [[String: Any]] else {
            throw unsupported()
        }
        let ids = (managed.first { ($0["Display Identifier"] as? String) == display }?["Spaces"] as? [[String: Any]]) ?? []
        let ordered = ids.compactMap { entry -> UInt64? in
            if let type = entry["type"] as? NSNumber, type.intValue != 0 { return nil }
            return (entry["id64"] as? NSNumber)?.uint64Value
        }
        let windowIDs = [NSNumber(value: id)] as NSArray
        let windowSpaces = unsafeBitCast(windowSpacesSymbol, to: CopyWindowSpaces.self)(
            connection, 0x7, windowIDs
        )?.takeRetainedValue() as? [NSNumber] ?? []
        guard let current = windowSpaces.first?.uint64Value,
              let target = WindowDesktopNavigation.target(in: ordered, current: current, offset: offset) else {
            throw WindowManagementError.operationFailed(L("window.error.noAdjacentDesktop"))
        }
        unsafeBitCast(moveSymbol, to: MoveWindows.self)(connection, windowIDs, target)
        let updated = unsafeBitCast(windowSpacesSymbol, to: CopyWindowSpaces.self)(
            connection, 0x7, windowIDs
        )?.takeRetainedValue() as? [NSNumber] ?? []
        guard updated.contains(where: { $0.uint64Value == target }) else { throw unsupported() }
    }

    private static func unsupported() -> WindowManagementError {
        .operationFailed(L("window.error.desktopUnavailable"))
    }
}
