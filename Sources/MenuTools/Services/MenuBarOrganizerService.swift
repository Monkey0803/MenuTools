import AppKit
import Observation

/// 菜单栏图标整理的状态机与生命周期。
///
/// 面板每次打开都会重建视图，所以布局、当前显示状态与后端必须由单例持有。
/// 生命周期跟着「菜单栏图标整理」插件启停：停用时必须把断言撤销、把本功能关掉的
/// 系统开关全部打开，并拆掉快捷键/独立图标/悬停计时器/点击转发。
@MainActor
@Observable
final class MenuBarOrganizerService {
    static let shared = MenuBarOrganizerService()

    // MARK: - 可观察状态

    private(set) var layout: MenuBarLayout
    private(set) var revealState: MenuBarRevealState = .collapsed
    private(set) var backend: MenuBarHidingBackend = .assessment
    /// 当前确实被隐藏的 App（含原生开关与断言协助的部分）。
    private(set) var concealedBundleIDs: [String] = []
    /// 想隐藏、但原生开关管不到的 App（系统元素等），它们仍然可见。
    private(set) var unconcealableBundleIDs: [String] = []
    private(set) var assertionStatus: MenuBarAssertionStatus = .inactive
    private(set) var lastScan: MenuBarItemInventory.Scan?
    private(set) var lastError: String?
    private(set) var isRunning = false
    private(set) var hotKeyRegistered = false
    private(set) var bridgedClickCount = 0
    private(set) var support: MenuBarSupport = .available
    private(set) var nativeAvailable = false
    private(set) var accessibilityTrusted = AXIsProcessTrusted()

    // MARK: - 设置（写入 UserDefaults）

    /// `nil` = 自动（可写原生开关就优先原生）。
    var preferredBackend: MenuBarHidingBackend? {
        didSet { persistSettings(); switchBackendIfNeeded() }
    }

    var revealOnHover: Bool {
        didSet { persistSettings(); syncHoverRevealer() }
    }

    /// 显示后自动重新隐藏的延迟（秒）；0 = 永不。
    var autoRehideDelay: TimeInterval {
        didSet { persistSettings() }
    }

    var hotKeyEnabled: Bool {
        didSet { persistSettings(); syncHotKey() }
    }

    var extraStatusItemEnabled: Bool {
        didSet { persistSettings(); syncExtraStatusItem() }
    }

    /// 原生模式下把系统元素（Spotlight 等）也用断言藏起来；代价是系统图标点击要转发。
    var concealSystemItems: Bool {
        didSet { persistSettings(); apply() }
    }

    /// 断言期间转发系统图标点击；关掉后时钟/电量/Wi‑Fi 会暂时点不动。
    var clickBridgeEnabled: Bool {
        didSet { persistSettings(); syncClickBridge() }
    }

    // MARK: - 便利读取

    var isSupported: Bool { support != .requiresMacOS27 }

    /// 已经分到「隐藏 / 始终隐藏」的 App 数。
    var assignedConcealableCount: Int {
        layout.sections.values.filter { $0 != .visible }.count
    }

    var isCollapsed: Bool { revealState == .collapsed }

    var canHide: Bool { !layout.sections.isEmpty }

    // MARK: - 内部状态

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let store: MenuBarLayoutStore
    @ObservationIgnored private let selfBundleID: String

    @ObservationIgnored private var assertionToken: MenuBarConcealmentToken?
    @ObservationIgnored private var applyTask: Task<Void, Never>?
    @ObservationIgnored private var pendingApply = false
    @ObservationIgnored private var verificationTask: Task<Void, Never>?
    @ObservationIgnored private var rehideTimer: Timer?
    @ObservationIgnored private var revealedAt = Date.distantPast
    @ObservationIgnored private var bridging = false
    @ObservationIgnored private var nativeWriteFailed = false
    @ObservationIgnored private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    @ObservationIgnored private var hoverRevealer: MenuBarHoverRevealer?
    @ObservationIgnored private var clickBridge: MenuBarClickBridge?
    @ObservationIgnored private var hotKey: MenuBarToggleHotKey?
    @ObservationIgnored private var statusItemController: MenuBarOrganizerStatusItemController?

    private init(defaults: UserDefaults = .standard, bundleID: String? = nil) {
        self.defaults = defaults
        self.selfBundleID = bundleID ?? Bundle.main.bundleIdentifier ?? "com.qoder.menutools"
        self.store = MenuBarLayoutStore(defaults: defaults)
        self.layout = MenuBarLayout()

        self.preferredBackend = defaults.string(forKey: SettingsKey.menuBarOrganizerBackend)
            .flatMap(MenuBarHidingBackend.init(rawValue:))
        self.revealOnHover = defaults.object(forKey: SettingsKey.menuBarOrganizerHoverReveal) == nil
            ? true
            : defaults.bool(forKey: SettingsKey.menuBarOrganizerHoverReveal)
        self.autoRehideDelay = defaults.object(forKey: SettingsKey.menuBarOrganizerAutoRehide) == nil
            ? 10
            : defaults.double(forKey: SettingsKey.menuBarOrganizerAutoRehide)
        self.hotKeyEnabled = defaults.object(forKey: SettingsKey.menuBarOrganizerHotKeyEnabled) == nil
            ? true
            : defaults.bool(forKey: SettingsKey.menuBarOrganizerHotKeyEnabled)
        self.extraStatusItemEnabled = defaults.bool(forKey: SettingsKey.menuBarOrganizerExtraStatusItem)
        self.concealSystemItems = defaults.bool(forKey: SettingsKey.menuBarOrganizerConcealSystemItems)
        self.clickBridgeEnabled = defaults.object(forKey: SettingsKey.menuBarOrganizerClickBridge) == nil
            ? true
            : defaults.bool(forKey: SettingsKey.menuBarOrganizerClickBridge)

        self.layout = store.load().sanitized(selfBundleID: self.selfBundleID)
        self.support = Self.currentSupport()
    }

    // MARK: - 生命周期

    func start() {
        guard !isRunning else { return }
        support = Self.currentSupport()
        accessibilityTrusted = AXIsProcessTrusted()
        nativeAvailable = MenuBarNativeBackend.isAvailable

        guard support != .requiresMacOS27 else {
            NSLog("[MenuBarOrganizer] macOS < 27, feature disabled")
            return
        }

        // 上一次崩溃可能留下关着的系统开关：先全部恢复再开始。
        if nativeAvailable { MenuBarNativeBackend.releaseAll() }

        backend = resolvedBackend()
        layout = store.load().sanitized(selfBundleID: selfBundleID)

        let bridge = MenuBarClickBridge { [weak self] location in
            Task { @MainActor [weak self] in
                await self?.bridgeClick(at: location)
            }
        }
        clickBridge = bridge
        hoverRevealer = MenuBarHoverRevealer { [weak self] in
            guard let self, self.isCollapsed else { return }
            self.set(.revealed)
        }
        hotKey = MenuBarToggleHotKey { [weak self] in
            self?.toggle()
        }

        installObservers()
        isRunning = true
        NSLog("[MenuBarOrganizer] started, backend: %@", backend.rawValue)

        syncHotKey()
        syncExtraStatusItem()
        apply()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        for observer in observers {
            observer.center.removeObserver(observer.token)
        }
        observers.removeAll()

        applyTask?.cancel()
        applyTask = nil
        pendingApply = false
        verificationTask?.cancel()
        verificationTask = nil
        rehideTimer?.invalidate()
        rehideTimer = nil

        hoverRevealer?.stop()
        hoverRevealer = nil
        clickBridge?.stop()
        clickBridge = nil
        hotKey?.stop()
        hotKey = nil
        hotKeyRegistered = false
        statusItemController?.remove()
        statusItemController = nil

        releaseEverything()
        revealState = .collapsed
        lastScan = nil
        NSLog("[MenuBarOrganizer] stopped, all icons restored")
    }

    private func installObservers() {
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didLaunchApplicationNotification) { service in
            service.apply()
            // 新 App 的图标要等它创建 status item 后才被 MenuBarAgent 跟踪。
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak service] in service?.apply() }
        }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didTerminateApplicationNotification) { service in
            service.apply()
        }
        observe(.default, NSApplication.didBecomeActiveNotification) { service in
            // 用户可能刚从「系统设置」授予权限回来。
            service.recheckCapabilities()
        }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { service in
            Task { await service.refreshSystemItemFrames() }
        }
    }

    private func observe(
        _ center: NotificationCenter,
        _ name: Notification.Name,
        _ body: @escaping @MainActor (MenuBarOrganizerService) -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                body(self)
            }
        }
        observers.append((center, token))
    }

    // MARK: - 用户动作

    func toggle() {
        set(isCollapsed ? .revealed : .collapsed)
    }

    func set(_ state: MenuBarRevealState) {
        guard state != revealState else { return }
        revealState = state
        if state == .revealed {
            revealedAt = Date()
            scheduleRehide()
        } else {
            rehideTimer?.invalidate()
            rehideTimer = nil
        }
        statusItemController?.update()
        apply()
    }

    func revealAll() {
        set(.revealedAll)
    }

    func hideAll() {
        set(.collapsed)
    }

    func assign(_ bundleID: String, to section: MenuBarItemSection) {
        guard !bundleID.isEmpty,
              bundleID != selfBundleID,
              bundleID != menuBarAgentBundleID else { return }
        layout.assign(bundleID, to: section)
        if !store.save(layout) {
            lastError = L("menuBar.organizer.error.layoutSaveFailed")
        }
        apply()
    }

    func resetLayout() {
        layout = MenuBarLayout()
        store.save(layout)
        apply()
    }

    /// 用户显式修复：把 MenuTools 自己在系统开关里打开（本功能永不隐藏自身）。
    func ensureSelfVisible() {
        do {
            _ = try MenuBarNativeBackend.allowSelf()
            recheckCapabilities()
            apply()
        } catch {
            lastError = String(describing: error)
        }
    }

    /// 本 App 在系统开关里的状态；`nil` 表示开关里没有它（默认可见）。
    func selfAllowedInNativeSwitch() -> Bool? {
        MenuBarNativeBackend.selfAllowed()
    }

    // MARK: - 扫描与列表

    func refreshInventory() async {
        guard isSupported else { return }
        accessibilityTrusted = AXIsProcessTrusted()
        let apps = MenuBarItemInventory.runningApps()
        lastScan = await MenuBarItemInventory.scan(apps)
        await refreshSystemItemFrames()
    }

    /// 设置页/面板用的一行行数据；`lastScan` 变化时会重新计算。
    func rows() -> [MenuBarAppRow] {
        let running = MenuBarItemInventory.runningApps().map(\.bundleID)
        return MenuBarOrganizerRows.make(
            scanned: (lastScan?.items ?? []).map { ($0.bundleID, $0.appName) },
            running: running,
            layout: layout,
            selfBundleID: selfBundleID,
            // 没有辅助功能权限时扫描拿不到图标，用运行中应用让用户仍能完成分区。
            includeUnscannedRunning: !accessibilityTrusted,
            displayName: { Self.displayName(for: $0) }
        )
    }

    static func displayName(for bundleID: String) -> String? {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let name = app.localizedName {
            return name
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    @MainActor
    static func icon(for bundleID: String) -> NSImage {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let icon = app.icon {
            return icon
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
    }

    // MARK: - 能力与权限

    func recheckCapabilities() {
        support = Self.currentSupport()
        accessibilityTrusted = AXIsProcessTrusted()
        nativeAvailable = MenuBarNativeBackend.isAvailable
        guard isRunning else { return }
        switchBackendIfNeeded()
        syncHoverRevealer()
        syncClickBridge()
    }

    private static func currentSupport() -> MenuBarSupport {
        MenuBarCapability.support(
            facts: MenuBarCapabilityFacts(
                osMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
                privateFrameworkAvailable: MenuBarAssessmentBackend.isAvailable
            )
        )
    }

    private func resolvedBackend() -> MenuBarHidingBackend {
        MenuBarBackendResolution.resolve(
            preferred: preferredBackend,
            nativeWritable: MenuBarNativeBackend.isAvailable,
            nativeWriteFailed: nativeWriteFailed
        )
    }

    private func switchBackendIfNeeded() {
        guard isRunning else { return }
        let next = resolvedBackend()
        guard next != backend else { return }
        NSLog("[MenuBarOrganizer] backend switch: %@ -> %@", backend.rawValue, next.rawValue)
        releaseEverything()
        backend = next
        apply()
    }

    // MARK: - 应用隐藏计划

    /// 合并密集调用：布局改动、应用启停、状态切换都会触发。
    func apply() {
        guard isRunning, isSupported else { return }
        if applyTask != nil {
            pendingApply = true
            return
        }
        applyTask = Task { [weak self] in
            guard let self else { return }
            repeat {
                self.pendingApply = false
                await self.applyOnce()
            } while self.pendingApply
            self.applyTask = nil
        }
    }

    private func applyOnce() async {
        // 转发点击时断言是被故意撤销的，此时不要装回去。
        guard !bridging else { return }

        accessibilityTrusted = AXIsProcessTrusted()
        let running = Set(MenuBarItemInventory.runningApps().map(\.bundleID))

        switch backend {
        case .native:
            do {
                // 原生开关是持久的：没运行的 App 也要关掉，重开后仍是隐藏状态。
                let wanted = Set(
                    layout.sections
                        .filter { MenuBarConcealmentPolicy.isConcealed($0.value, in: revealState) }
                        .keys
                ).subtracting([selfBundleID, menuBarAgentBundleID])
                let untracked = try MenuBarNativeBackend.apply(concealed: wanted)
                lastError = nil
                nativeAvailable = true
                let residue = untracked.intersection(running)

                var assisted = Set<String>()
                if concealSystemItems, !residue.isEmpty {
                    let residueLayout = MenuBarLayout(
                        sections: Dictionary(uniqueKeysWithValues: residue.map { ($0, MenuBarItemSection.hidden) })
                    )
                    let plan = MenuBarConcealmentPlanner.plan(
                        layout: residueLayout, state: .collapsed,
                        runningBundleIDs: running, selfBundleID: selfBundleID
                    )
                    if await applyAssertion(plan) { assisted = residue }
                } else {
                    _ = await applyAssertion(nil)
                }

                unconcealableBundleIDs = residue.subtracting(assisted).sorted()
                concealedBundleIDs = wanted.subtracting(untracked).union(assisted).sorted()
                if !assisted.isEmpty {
                    // 原生 + 断言协助：无法可靠验证，标记为已生效但不做自检。
                    assertionStatus = .active
                }
            } catch {
                lastError = String(describing: error)
                NSLog("[MenuBarOrganizer] native write failed, falling back to assertion: %@", String(describing: error))
                nativeWriteFailed = true
                backend = .assessment
                await applyFullAssertion(running: running)
            }
        case .assessment:
            await applyFullAssertion(running: running)
        }

        syncHoverRevealer()
        syncClickBridge()
        syncExtraStatusItem()
    }

    private func applyFullAssertion(running: Set<String>) async {
        let plan = MenuBarConcealmentPlanner.plan(
            layout: layout, state: revealState,
            runningBundleIDs: running, selfBundleID: selfBundleID
        )
        guard await applyAssertion(plan) else { return }
        lastError = nil
        concealedBundleIDs = plan?.concealedBundleIDs ?? []
        unconcealableBundleIDs = []
        scheduleAssertionVerification(concealed: Set(concealedBundleIDs))
        NSLog("[MenuBarOrganizer] assertion plan: %@", concealedBundleIDs.joined(separator: ", "))
    }

    /// 装/撤断言。`nil` 表示撤销；返回 false 表示装不上（错误已写入 `lastError`）。
    @discardableResult
    private func applyAssertion(_ plan: MenuBarConcealmentPlan?) async -> Bool {
        guard plan?.allowedBundleIDs != assertionToken?.allowedBundleIDs else { return true }
        let previous = assertionToken

        if let plan {
            guard support == .available, MenuBarAssessmentBackend.isAvailable else {
                lastError = L("menuBar.organizer.error.frameworkUnavailable")
                return false
            }
            do {
                // 先装新断言再撤旧的：中间不会闪回全部图标。
                assertionToken = try await MenuBarAssessmentBackend.activate(
                    allowedBundleIDs: plan.allowedBundleIDs
                )
            } catch {
                lastError = String(describing: error)
                return false
            }
        } else {
            assertionToken = nil
        }
        if let previous { MenuBarAssessmentBackend.invalidate(previous) }

        let active = assertionToken != nil
        clickBridge?.setAssertionActive(active)
        assertionStatus = active ? (accessibilityTrusted ? .active : .unverified) : .inactive
        if active {
            // 图标增减会挪动系统图标的位置，稍等布局稳定后刷新点击转发用的帧。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                Task { @MainActor [weak self] in await self?.refreshSystemItemFrames() }
            }
        }
        return true
    }

    private func releaseEverything() {
        verificationTask?.cancel()
        verificationTask = nil
        if let token = assertionToken {
            MenuBarAssessmentBackend.invalidate(token)
        }
        assertionToken = nil
        assertionStatus = .inactive
        clickBridge?.setAssertionActive(false)
        if MenuBarNativeBackend.isAvailable {
            MenuBarNativeBackend.releaseAll()
        }
        concealedBundleIDs = []
        unconcealableBundleIDs = []
    }

    // MARK: - 断言生效性自检

    /// 非 Developer ID 签名时，断言会「成功」但系统不采纳。这里在应用后回读一次 AX：
    /// 被隐藏的 App 仍能被读到图标，就说明断言没生效，必须告诉用户换原生开关或签 Developer ID。
    private func scheduleAssertionVerification(concealed: Set<String>) {
        verificationTask?.cancel()
        verificationTask = nil
        guard backend == .assessment, !concealed.isEmpty else {
            if assertionToken != nil { assertionStatus = accessibilityTrusted ? .active : .unverified }
            return
        }
        guard accessibilityTrusted, let token = assertionToken else {
            assertionStatus = .unverified
            return
        }
        verificationTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard let self, !Task.isCancelled, self.assertionToken === token else { return }
            let apps = MenuBarItemInventory.apps(forBundleIDs: concealed)
            guard !apps.isEmpty else {
                // 一个都没在运行：没有可验证的对象。
                self.assertionStatus = .active
                return
            }
            let counts = await MenuBarItemInventory.itemCounts(apps)
            guard !Task.isCancelled, self.assertionToken === token else { return }
            let stillVisible = counts.filter { $0.value > 0 }
            if stillVisible.isEmpty {
                self.assertionStatus = .active
                if self.lastError == L("menuBar.organizer.error.assertionIneffective") {
                    self.lastError = nil
                }
            } else {
                self.assertionStatus = .ineffective
                self.lastError = L("menuBar.organizer.error.assertionIneffective")
                NSLog(
                    "[MenuBarOrganizer] assertion ineffective (signature is probably not Developer ID): %@",
                    stillVisible.keys.sorted().joined(separator: " ")
                )
            }
        }
    }

    // MARK: - 点击转发

    private func refreshSystemItemFrames() async {
        guard let pid = MenuBarItemInventory.menuBarAgentPID() else {
            clickBridge?.setSystemFrames([])
            return
        }
        let frames = await MenuBarItemInventory.systemItemFrames(pid: pid)
        clickBridge?.setSystemFrames(frames)
    }

    /// 断言期间系统图标点不动：撤断言 → 稍等 → 重放点击 → 重新应用。
    /// 抬起的空窗期取 120 ms（上游实测 80–120 ms 可做到 0 丢点击，且早于面板出现）。
    private func bridgeClick(at location: CGPoint) async {
        guard let token = assertionToken, !bridging else {
            MenuBarClickBridge.replayClick(at: location)
            return
        }
        bridging = true
        MenuBarAssessmentBackend.invalidate(token)
        assertionToken = nil
        assertionStatus = .inactive
        clickBridge?.setAssertionActive(false)
        // MenuBarAgent 会忽略撤断言后立刻到达的点击。
        try? await Task.sleep(for: .milliseconds(30))
        MenuBarClickBridge.replayClick(at: location)
        try? await Task.sleep(for: .milliseconds(120))
        bridging = false
        bridgedClickCount += 1
        apply()
    }

    // MARK: - 辅助设施

    private func syncHotKey() {
        guard isRunning, isSupported, hotKeyEnabled else {
            hotKey?.stop()
            hotKeyRegistered = false
            return
        }
        guard let hotKey else { return }
        hotKeyRegistered = hotKey.start()
    }

    private func syncExtraStatusItem() {
        guard isRunning, isSupported, extraStatusItemEnabled else {
            statusItemController?.remove()
            statusItemController = nil
            return
        }
        if statusItemController == nil {
            statusItemController = MenuBarOrganizerStatusItemController(
                state: { [weak self] in self?.revealState ?? .collapsed },
                onToggle: { [weak self] in self?.toggle() },
                onRevealAll: { [weak self] in self?.revealAll() },
                onArrange: { MenuBarStatusItemController.shared.showSettings(.menuBarOrganizer) }
            )
        }
        statusItemController?.update()
    }

    private func syncHoverRevealer() {
        guard isRunning, isSupported, revealOnHover, !concealedBundleIDs.isEmpty,
              accessibilityTrusted else {
            hoverRevealer?.stop()
            return
        }
        hoverRevealer?.start()
    }

    private func syncClickBridge() {
        guard isRunning, isSupported, clickBridgeEnabled, assertionToken != nil else {
            clickBridge?.stop()
            return
        }
        clickBridge?.start()
    }

    // MARK: - 自动重隐

    private func scheduleRehide() {
        rehideTimer?.invalidate()
        rehideTimer = nil
        guard autoRehideDelay > 0 else { return }
        rehideTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.rehideTick() }
        }
    }

    private func rehideTick() {
        guard revealState == .revealed else {
            rehideTimer?.invalidate()
            rehideTimer = nil
            return
        }
        let elapsed = Date().timeIntervalSince(revealedAt)
        let menuOpen = MenuBarMenuState.isMenuOpen
        let pointerInMenuBar = MenuBarMenuState.isPointerInMenuBar
        if MenuBarAutoRehideRule.shouldRehide(
            state: revealState,
            elapsed: elapsed,
            delay: autoRehideDelay,
            menuOpen: menuOpen,
            pointerInMenuBar: pointerInMenuBar
        ) {
            rehideTimer?.invalidate()
            rehideTimer = nil
            set(.collapsed)
        }
    }

    // MARK: - 设置持久化

    private func persistSettings() {
        if let preferredBackend {
            defaults.set(preferredBackend.rawValue, forKey: SettingsKey.menuBarOrganizerBackend)
        } else {
            defaults.removeObject(forKey: SettingsKey.menuBarOrganizerBackend)
        }
        defaults.set(revealOnHover, forKey: SettingsKey.menuBarOrganizerHoverReveal)
        defaults.set(autoRehideDelay, forKey: SettingsKey.menuBarOrganizerAutoRehide)
        defaults.set(hotKeyEnabled, forKey: SettingsKey.menuBarOrganizerHotKeyEnabled)
        defaults.set(extraStatusItemEnabled, forKey: SettingsKey.menuBarOrganizerExtraStatusItem)
        defaults.set(concealSystemItems, forKey: SettingsKey.menuBarOrganizerConcealSystemItems)
        defaults.set(clickBridgeEnabled, forKey: SettingsKey.menuBarOrganizerClickBridge)
    }
}
