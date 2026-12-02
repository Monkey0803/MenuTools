import Foundation
import Testing
@testable import MenuTools

@Test("菜单栏分区默认是显示，改回显示会删除键")
func menuBarLayoutAssignsAndFallsBackToVisible() {
    var layout = MenuBarLayout()
    #expect(layout.section(for: "com.example.a") == .visible)

    layout.assign("com.example.a", to: .hidden)
    #expect(layout.sections == ["com.example.a": .hidden])

    layout.assign("com.example.a", to: .alwaysHidden)
    #expect(layout.section(for: "com.example.a") == .alwaysHidden)

    layout.assign("com.example.a", to: .visible)
    #expect(layout.sections.isEmpty)
}

@Test("布局会剔除自身、菜单栏服务与空标识，并丢掉多余的显示项")
func menuBarLayoutSanitizesReservedBundleIDs() {
    var layout = MenuBarLayout(sections: [
        "com.qoder.menutools": .hidden,
        menuBarAgentBundleID: .alwaysHidden,
        "": .hidden,
        "com.example.a": .hidden,
        "com.example.b": .visible
    ])
    layout.version = 1

    let sanitized = layout.sanitized(selfBundleID: "com.qoder.menutools")
    #expect(sanitized.sections == ["com.example.a": .hidden])
}

@Test("布局随 JSON 往返，损坏数据回退空布局而不是崩溃")
func menuBarLayoutStoreRoundTripsAndDegrades() throws {
    let suiteName = "MenuBarLayoutTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let store = MenuBarLayoutStore(defaults: defaults)

    #expect(store.load() == MenuBarLayout())

    var layout = MenuBarLayout()
    layout.assign("com.example.a", to: .hidden)
    layout.assign("com.example.b", to: .alwaysHidden)
    store.save(layout)
    #expect(store.load() == layout)

    defaults.set(Data("不是 JSON".utf8), forKey: MenuBarLayoutStore.defaultsKey)
    #expect(store.load() == MenuBarLayout())
}

@Test("macOS 27 之前、私有框架缺失与可用三种情况给出不同降级结论")
func menuBarSupportReflectsSystemAndFramework() {
    #expect(MenuBarCapability.support(
        facts: MenuBarCapabilityFacts(osMajorVersion: 26, privateFrameworkAvailable: true)
    ) == .requiresMacOS27)
    #expect(MenuBarCapability.support(
        facts: MenuBarCapabilityFacts(osMajorVersion: 27, privateFrameworkAvailable: false)
    ) == .frameworkUnavailable)
    #expect(MenuBarCapability.support(
        facts: MenuBarCapabilityFacts(osMajorVersion: 27, privateFrameworkAvailable: true)
    ) == .available)
}

@Test("隐藏方式解析：自动时优先原生开关，写入失败后锁定断言")
func menuBarBackendResolutionPrefersNativeAndRespectsFailures() {
    #expect(MenuBarBackendResolution.resolve(
        preferred: nil, nativeWritable: true, nativeWriteFailed: false
    ) == .native)
    #expect(MenuBarBackendResolution.resolve(
        preferred: nil, nativeWritable: false, nativeWriteFailed: false
    ) == .assessment)
    // 原生写入失败后不能反复回切，否则会每 5 秒抖动一次
    #expect(MenuBarBackendResolution.resolve(
        preferred: nil, nativeWritable: true, nativeWriteFailed: true
    ) == .assessment)
    // 用户显式选择断言时优先用户选择
    #expect(MenuBarBackendResolution.resolve(
        preferred: .assessment, nativeWritable: true, nativeWriteFailed: false
    ) == .assessment)
    #expect(MenuBarBackendResolution.resolve(
        preferred: .native, nativeWritable: false, nativeWriteFailed: false
    ) == .assessment)
}
