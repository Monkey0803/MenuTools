import SwiftUI

/// 主面板里的「菜单栏图标整理」卡片。
///
/// 面板是 MenuTools 的常驻入口：隐藏图标之后，用户仍然从这里一键恢复，
/// 不需要记住快捷键；没有分配任何分区时主按钮引导到整理页，避免空点。
struct MenuBarOrganizerCard: View {
    let service: MenuBarOrganizerService
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "menubar.rectangle")
                    .font(.title3)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("plugin.menu-bar-organizer.title"))
                        .font(.callout.weight(.medium))
                    Text(statusText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(action: openSettings) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("menuBar.organizer.action.arrange"))
                .help(L("menuBar.organizer.action.arrange"))
            }

            if service.isSupported {
                HStack(spacing: 8) {
                    if service.canHide {
                        Button {
                            service.toggle()
                        } label: {
                            Label(
                                service.isCollapsed
                                    ? L("menuBar.organizer.action.reveal")
                                    : L("menuBar.organizer.action.hide"),
                                systemImage: service.isCollapsed ? "eye" : "eye.slash"
                            )
                            .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    } else {
                        Button {
                            openSettings()
                        } label: {
                            Label(L("menuBar.organizer.action.arrange"), systemImage: "slider.horizontal.3")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if service.revealState == .revealed {
                        Button(L("menuBar.organizer.action.revealAll")) {
                            service.revealAll()
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .controlSize(.small)
                    }
                    Spacer(minLength: 0)
                }

                if let error = service.lastError {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .controlCenterSurface(interactive: true)
    }

    private var statusText: String {
        guard service.isSupported else {
            return L("menuBar.organizer.needMacOS27")
        }
        if service.concealedBundleIDs.isEmpty {
            return L("menuBar.organizer.card.allVisible")
        }
        let count = service.concealedBundleIDs.count
        return service.isCollapsed
            ? L("menuBar.organizer.card.hiddenCount", count)
            : L("menuBar.organizer.card.revealedCount", count)
    }
}
