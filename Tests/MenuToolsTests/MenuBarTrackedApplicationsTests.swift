import Foundation
import Testing
@testable import MenuTools

// 与 macOS 27 实际偏好同形的 fixture：扁平数组交替「键, 值」，键是 {"bundle": {"_0": id}}，
// 值里只有 isAllowed 需要改，其余字段（location / menuItemLocations）必须原样保留。
private func bundleKey(_ id: String) -> [String: Any] { ["bundle": ["_0": id]] }
private func bundleValue(_ id: String, allowed: Bool) -> [String: Any] {
    ["location": bundleKey(id), "menuItemLocations": [bundleKey(id)], "isAllowed": allowed]
}
nonisolated(unsafe) private let adhocEntry: [String: Any] = ["adhocBinary": ["_0": ["relative": "file:///tmp/x"]]]
nonisolated(unsafe) private let sampleTracked: [Any] = [
    bundleKey("a"), bundleValue("a", allowed: true),
    adhocEntry, ["isAllowed": true],
    bundleKey("b"), bundleValue("b", allowed: false),
    bundleKey("c"), bundleValue("c", allowed: true)
]

@Test("只读 bundle 键的 isAllowed，跳过 adhoc 项")
func trackedApplicationsReadsBundleStatesOnly() {
    #expect(MenuBarTrackedApplications.allowedStates(in: sampleTracked) == ["a": true, "b": false, "c": true])
    #expect(MenuBarTrackedApplications.entries(in: sampleTracked).count == 4)
    #expect(MenuBarTrackedApplications.bundleID(ofKey: adhocEntry) == nil)
}

@Test("改写只动 isAllowed，其余字段与条目数量保持不变")
func trackedApplicationsTogglesOnlyIsAllowed() {
    let (result, changed) = MenuBarTrackedApplications.settingAllowed(false, for: ["a", "b", "zz"], in: sampleTracked)
    // b 已经关着，zz 不存在：只有 a 是真正被改动的
    #expect(changed == ["a"])
    #expect(MenuBarTrackedApplications.allowedStates(in: result) == ["a": false, "b": false, "c": true])
    #expect(result.count == sampleTracked.count)

    let a = result[1] as? [String: Any]
    #expect(a?["location"] != nil)
    #expect(a?["menuItemLocations"] != nil)
    #expect(a?["isAllowed"] as? Bool == false)
    // adhoc 条目保持不动
    #expect((result[3] as? [String: Any])?["isAllowed"] as? Bool == true)
}

@Test("重复条目按「任一打开即打开」处理，写回时逐条更新")
func trackedApplicationsTreatsDuplicatesAsAnyAllowed() {
    let duplicated: [Any] = [
        bundleKey("a"), bundleValue("a", allowed: false),
        bundleKey("a"), bundleValue("a", allowed: true)
    ]
    #expect(MenuBarTrackedApplications.allowedStates(in: duplicated) == ["a": true])
    let (closed, changed) = MenuBarTrackedApplications.settingAllowed(false, for: ["a"], in: duplicated)
    #expect(changed == ["a"])
    #expect(MenuBarTrackedApplications.allowedStates(in: closed) == ["a": false])
}

@Test("二进制 plist 编解码往返不会丢失结构")
func trackedApplicationsRoundTripsBinaryPlist() throws {
    let data = try MenuBarTrackedApplications.encode(sampleTracked)
    let decoded = try #require(MenuBarTrackedApplications.decode(data))
    #expect(MenuBarTrackedApplications.allowedStates(in: decoded)
        == MenuBarTrackedApplications.allowedStates(in: sampleTracked))
    #expect(decoded.count == sampleTracked.count)
}

@Test("Helper 进程的开关归到容器主应用，未被跟踪的标识返回 nil")
func trackedApplicationsResolvesContainingApp() {
    let states = ["com.google.GeminiMacOS": true, "a": false]
    #expect(MenuBarTrackedApplications.trackedKey(for: "a", states: states, containers: []) == "a")
    #expect(MenuBarTrackedApplications.trackedKey(
        for: "com.google.GeminiMacOS.launcher", states: states, containers: ["com.google.GeminiMacOS"]
    ) == "com.google.GeminiMacOS")
    // 系统元素（Spotlight 等）不在开关里
    #expect(MenuBarTrackedApplications.trackedKey(for: "com.apple.campo", states: states, containers: []) == nil)
}

@Test("切换计划只关原本打开的、只重开自己关过的，且单列未跟踪项")
func nativeTogglePlanNeverTouchesUserChoices() {
    // b 是用户自己在系统设置里关掉的（不在 recorded 里）：绝不能擅自打开。
    let plan = MenuBarNativeTogglePlan.make(
        concealed: ["a", "new"],
        states: ["a": true, "b": false, "c": false],
        recorded: ["c"]
    )
    #expect(plan.toDisallow == ["a"])
    #expect(plan.toAllow == ["c"])
    #expect(plan.untracked == ["new"])

    // 已经关掉的目标不需要重复写偏好
    let stable = MenuBarNativeTogglePlan.make(
        concealed: ["a"], states: ["a": false], recorded: ["a"]
    )
    #expect(stable.toDisallow.isEmpty)
    #expect(stable.toAllow.isEmpty)
    #expect(stable.untracked.isEmpty)
}
