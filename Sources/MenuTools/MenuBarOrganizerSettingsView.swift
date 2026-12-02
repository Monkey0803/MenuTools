import AppKit
import SwiftUI

/// 菜单栏图标整理的设置页：权限、按 App 分区、行为开关与诊断。
///
/// 上游 Bar27 用独立窗口「Organiser la barre」承载这些内容；MenuTools 的约定是设置页，
/// 面板卡片与深链都跳到这里，避免再养一个窗口控制器。
struct MenuBarOrganizerSettingsView: View {
    @State private var service = MenuBarOrganizerService.shared
    @State private var rows: [MenuBarAppRow] = []
    @State private var isScanning = false
    @State private var selfAllowedInSwitch: Bool?
    @State private var confirmReset = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if service.support == .requiresMacOS27 {
                    unsupportedBanner
                } else {
                    permissionSection
                    applicationSection
                    behaviorSection
                    diagnosticsSection
                }
            }
            .padding(18)
        }
        .task { await refreshAll(scan: true) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // 从「系统设置」授权回来：只刷新权限状态，不必重新扫描全量图标。
            Task { await refreshAll(scan: false) }
        }
        .confirmationDialog(
            L("menuBar.organizer.settings.reset"),
            isPresented: $confirmReset
        ) {
            Button(L("menuBar.organizer.settings.reset.confirm"), role: .destructive) {
                service.resetLayout()
                Task { await refreshAll(scan: false) }
            }
        } message: {
            Text(L("menuBar.organizer.settings.reset.detail"))
        }
    }

    // MARK: - 状态与权限

    private var unsupportedBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(L("menuBar.organizer.needMacOS27")).bold()
                Text(L("menuBar.organizer.settings.unsupported.detail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var permissionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if service.support == .frameworkUnavailable {
                banner(
                    symbol: "info.circle.fill",
                    tint: .orange,
                    title: L("menuBar.organizer.settings.frameworkUnavailable"),
                    detail: L("menuBar.organizer.settings.frameworkUnavailable.detail")
                )
            }

            AccessibilityPermissionNotice(isTrusted: service.accessibilityTrusted) {
                service.recheckCapabilities()
            }

            if !service.nativeAvailable {
                banner(
                    symbol: "externaldrive.badge.exclamationmark",
                    tint: .orange,
                    title: L("menuBar.organizer.settings.fda.title"),
                    detail: L("menuBar.organizer.settings.fda.detail"),
                    actions: AnyView(
                        HStack(spacing: 8) {
                            Button(L("menuBar.organizer.settings.openFDASettings")) {
                                openFullDiskAccessSettings()
                            }
                            Button(L("menuBar.organizer.settings.revealApp")) {
                                NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                            }
                            Button(L("menuBar.organizer.settings.recheck")) {
                                Task { await refreshAll(scan: false) }
                            }
                        }
                        .controlSize(.small)
                    )
                )
            }

            if service.backend == .native, selfAllowedInSwitch == false {
                banner(
                    symbol: "eye.slash.circle.fill",
                    tint: .red,
                    title: L("menuBar.organizer.settings.selfHidden.title"),
                    detail: L("menuBar.organizer.settings.selfHidden.detail"),
                    actions: AnyView(
                        Button(L("menuBar.organizer.settings.selfHidden.fix")) {
                            service.ensureSelfVisible()
                            selfAllowedInSwitch = service.selfAllowedInNativeSwitch()
                        }
                        .controlSize(.small)
                    )
                )
            }
        }
    }

    private func banner(
        symbol: String,
        tint: Color,
        title: String,
        detail: String,
        actions: AnyView? = nil
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).bold()
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let actions { actions }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - 应用列表

    private var applicationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(L("menuBar.organizer.settings.apps"))
                    .font(.headline)
                if isScanning {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Button(L("menuBar.organizer.action.refresh")) {
                    Task { await refreshAll(scan: true) }
                }
                .controlSize(.small)
                .disabled(isScanning)
            }

            Text(L("menuBar.organizer.settings.intro"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if rows.isEmpty {
                Text(L("menuBar.organizer.settings.empty"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Table(rows) {
                    TableColumn(L("menuBar.organizer.settings.column.app")) { row in
                        HStack(spacing: 8) {
                            Image(nsImage: MenuBarOrganizerService.icon(for: row.bundleID))
                                .resizable()
                                .frame(width: 18, height: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(row.name)
                                Text(row.isRunning ? row.bundleID : L("menuBar.organizer.settings.notRunning", row.bundleID))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .opacity(row.isRunning ? 1 : 0.6)
                            if service.unconcealableBundleIDs.contains(row.bundleID) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                                    .help(L("menuBar.organizer.settings.unconcealableHint", row.name))
                            }
                        }
                    }
                    TableColumn(L("menuBar.organizer.settings.column.icons")) { row in
                        Text(row.itemCount > 0 ? "\(row.itemCount)" : "–")
                            .monospacedDigit()
                    }
                    .width(48)
                    TableColumn(L("menuBar.organizer.settings.column.section")) { row in
                        Picker("", selection: sectionBinding(for: row)) {
                            Text(L("menuBar.organizer.section.visible")).tag(MenuBarItemSection.visible)
                            Text(L("menuBar.organizer.section.hidden")).tag(MenuBarItemSection.hidden)
                            Text(L("menuBar.organizer.section.alwaysHidden")).tag(MenuBarItemSection.alwaysHidden)
                        }
                        .labelsHidden()
                    }
                    .width(150)
                }
                .frame(height: 230)
            }
        }
    }

    private func sectionBinding(for row: MenuBarAppRow) -> Binding<MenuBarItemSection> {
        Binding(
            get: { service.layout.section(for: row.bundleID) },
            set: { section in
                service.assign(row.bundleID, to: section)
                rows = service.rows()
            }
        )
    }

    // MARK: - 行为设置

    private var behaviorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("menuBar.organizer.settings.behavior"))
                .font(.headline)
            Form {
                Picker(L("menuBar.organizer.settings.backend"), selection: backendBinding) {
                    Text(L("menuBar.organizer.settings.backend.auto")).tag(MenuBarHidingBackend?.none)
                    Text(L("menuBar.organizer.settings.backend.native")).tag(MenuBarHidingBackend?.some(.native))
                    Text(L("menuBar.organizer.settings.backend.assessment")).tag(MenuBarHidingBackend?.some(.assessment))
                }
                Toggle(L("menuBar.organizer.settings.hover"), isOn: hoverBinding)
                Picker(L("menuBar.organizer.settings.rehide"), selection: rehideBinding) {
                    Text(L("menuBar.organizer.settings.rehide.never")).tag(0.0)
                    Text(L("menuBar.organizer.settings.rehide.seconds", 5)).tag(5.0)
                    Text(L("menuBar.organizer.settings.rehide.seconds", 10)).tag(10.0)
                    Text(L("menuBar.organizer.settings.rehide.seconds", 30)).tag(30.0)
                }
                Toggle(L("menuBar.organizer.settings.hotkey"), isOn: hotKeyBinding)
                if service.hotKeyEnabled, service.isRunning, !service.hotKeyRegistered {
                    Text(L("menuBar.organizer.settings.hotkey.failed", MenuBarToggleHotKey.defaultShortcut.displayName))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Toggle(L("menuBar.organizer.settings.extraStatusItem"), isOn: extraStatusItemBinding)
                if service.backend == .native {
                    Toggle(isOn: concealSystemItemsBinding) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("menuBar.organizer.settings.concealSystemItems"))
                            Text(L("menuBar.organizer.settings.concealSystemItems.detail"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if service.assertionStatus != .inactive {
                    Toggle(isOn: clickBridgeBinding) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("menuBar.organizer.settings.clickBridge"))
                            Text(L("menuBar.organizer.settings.clickBridge.detail"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var backendBinding: Binding<MenuBarHidingBackend?> {
        Binding(get: { service.preferredBackend }, set: { service.preferredBackend = $0 })
    }

    private var hoverBinding: Binding<Bool> {
        Binding(get: { service.revealOnHover }, set: { service.revealOnHover = $0 })
    }

    private var rehideBinding: Binding<Double> {
        Binding(get: { service.autoRehideDelay }, set: { service.autoRehideDelay = $0 })
    }

    private var hotKeyBinding: Binding<Bool> {
        Binding(get: { service.hotKeyEnabled }, set: { service.hotKeyEnabled = $0 })
    }

    private var extraStatusItemBinding: Binding<Bool> {
        Binding(get: { service.extraStatusItemEnabled }, set: { service.extraStatusItemEnabled = $0 })
    }

    private var concealSystemItemsBinding: Binding<Bool> {
        Binding(get: { service.concealSystemItems }, set: { service.concealSystemItems = $0 })
    }

    private var clickBridgeBinding: Binding<Bool> {
        Binding(get: { service.clickBridgeEnabled }, set: { service.clickBridgeEnabled = $0 })
    }

    // MARK: - 诊断

    private var diagnosticsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("menuBar.organizer.settings.diagnostics"))
                .font(.headline)
            Text(L("menuBar.organizer.settings.backend.current", backendName))
            Text(assertionSummary)
            if let scan = service.lastScan {
                Text(L("menuBar.organizer.settings.scanSummary", scan.items.count, Int(scan.duration * 1000)))
            }
            Text(L(
                "menuBar.organizer.settings.concealed",
                concealedSummary.isEmpty ? L("menuBar.organizer.settings.none") : concealedSummary
            ))
            if !service.unconcealableBundleIDs.isEmpty {
                Text(L("menuBar.organizer.settings.unconcealable", unconcealableSummary))
                    .foregroundStyle(.orange)
            }
            if let error = service.lastError {
                Text(error).foregroundStyle(.red)
            }

            HStack(spacing: 8) {
                Button(L("menuBar.organizer.action.revealAll")) {
                    service.revealAll()
                }
                .disabled(service.concealedBundleIDs.isEmpty)
                Button(L("menuBar.organizer.settings.reset")) {
                    confirmReset = true
                }
                .disabled(service.layout.sections.isEmpty)
            }
            .controlSize(.small)
            .padding(.top, 2)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var backendName: String {
        switch service.backend {
        case .native: return L("menuBar.organizer.settings.backend.native")
        case .assessment: return L("menuBar.organizer.settings.backend.assessment")
        }
    }

    private var assertionSummary: String {
        switch service.assertionStatus {
        case .inactive: return L("menuBar.organizer.settings.assertion.inactive")
        case .active: return L("menuBar.organizer.settings.assertion.active")
        case .ineffective: return L("menuBar.organizer.settings.assertion.ineffective")
        case .unverified: return L("menuBar.organizer.settings.assertion.unverified")
        }
    }

    private var concealedSummary: String {
        service.concealedBundleIDs
            .map { MenuBarOrganizerService.displayName(for: $0) ?? $0 }
            .joined(separator: ", ")
    }

    private var unconcealableSummary: String {
        service.unconcealableBundleIDs
            .map { MenuBarOrganizerService.displayName(for: $0) ?? $0 }
            .joined(separator: ", ")
    }

    // MARK: - 刷新

    private func refreshAll(scan: Bool) async {
        service.recheckCapabilities()
        selfAllowedInSwitch = service.selfAllowedInNativeSwitch()
        if scan {
            isScanning = true
            await service.refreshInventory()
            isScanning = false
        }
        rows = service.rows()
        selfAllowedInSwitch = service.selfAllowedInNativeSwitch()
    }

    private func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
