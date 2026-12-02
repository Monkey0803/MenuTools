import SwiftUI

/// 由全局快捷键调出的紧凑窗口管理面板。
struct WindowManagementQuickAccessView: View {
    @State private var windowService = WindowManagementService.shared
    @State private var shortcutService = WindowShortcutService.shared
    @State private var errorMessage: String?
    @State private var query = ""
    @FocusState private var panelHasFocus: Bool
    let dismiss: () -> Void

    var body: some View {
        content
            .focusable()
            .focused($panelHasFocus)
            .focusEffectDisabled()
            .defaultFocus($panelHasFocus, true)
            .onAppear {
                query = ""
                errorMessage = nil
                panelHasFocus = true
            }
            // 面板内的布局操作不关闭弹窗；Esc 和点击弹窗外部仍可关闭。
            .onExitCommand(perform: dismiss)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "macwindow.on.rectangle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                Text(L("window.title"))
                    .font(.caption.weight(.semibold))
                Spacer()
            }

            Text(L("window.quickAccess.targetHint"))
                .font(.caption2)
                .foregroundStyle(.secondary)

            layoutSearchField

            ScrollView {
                if !windowService.configuration.presets.isEmpty, trimmedQuery.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("window.manager.presets"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(windowService.configuration.presets) { preset in
                            presetButton(preset)
                        }
                    }
                    .padding(.bottom, 6)
                }

                if !trimmedQuery.isEmpty {
                    if filteredLayouts.isEmpty {
                        Text(L("window.manager.layoutSearchEmpty"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 8),
                                GridItem(.flexible(), spacing: 8)
                            ],
                            spacing: 6
                        ) {
                            ForEach(filteredLayouts) { layoutButton($0) }
                        }
                    }
                } else {
                    ForEach(WindowLayoutGrouping.sections { L($0.titleKey) }, id: \.group) { section in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            Image(systemName: section.group.symbol)
                                .font(.caption2)
                            Text(L(section.group.titleKey))
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.secondary)

                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 8),
                                GridItem(.flexible(), spacing: 8)
                            ],
                            spacing: 6
                        ) {
                            ForEach(section.layouts) { layout in
                                layoutButton(layout)
                            }
                        }
                        }
                        .padding(.bottom, 6)
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption2)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
            }
        }
        .padding(14)
        .frame(width: 340, height: 430, alignment: .top)
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredLayouts: [WindowLayout] {
        WindowLayoutGrouping.sections(query: trimmedQuery) { L($0.titleKey) }.flatMap(\.layouts)
    }

    private var layoutSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.caption2)
                .foregroundStyle(.secondary)
            TextField(L("window.manager.layoutSearch"), text: $query)
                .textFieldStyle(.plain)
                .font(.caption)
                .onKeyPress(.escape) {
                    dismiss()
                    return .handled
                }
                // 此前搜索框回车无效，用户只能点选；现在回车直接套用第一个匹配的布局。
                .onSubmit {
                    if let first = filteredLayouts.first {
                        apply(first)
                    }
                }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 7))
    }

    private func layoutButton(_ layout: WindowLayout) -> some View {
        Button {
            apply(layout)
        } label: {
            HStack(spacing: 6) {
                WindowLayoutIcon(layout: layout)
                    .frame(width: 16, height: 12)
                Text(L(layout.titleKey))
                    .font(.caption)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .controlCenterHover(shape: AnyShape(.rect(cornerRadius: 8)))
        .accessibilityLabel(L(layout.titleKey))
    }

    /// 固定尺寸预设排在布局网格之前：它们是用户自己命名的高频动作。
    private func presetButton(_ preset: WindowLayoutPreset) -> some View {
        Button {
            apply(preset)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: preset.hasCustomFrame ? "ruler" : "bookmark")
                    .font(.caption2)
                    .foregroundStyle(.tint)
                    .frame(width: 16)
                Text(preset.name)
                    .font(.caption)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let binding = shortcutService.presetBinding(for: preset.id) {
                    Text(binding.displayName)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                } else if preset.hasCustomFrame {
                    Text(L("window.manager.presetFrame"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .controlCenterHover(shape: AnyShape(.rect(cornerRadius: 8)))
        .accessibilityLabel(preset.name)
    }

    private func apply(_ layout: WindowLayout) {
        // 快捷键触发时服务已记录外部前台应用；此处不激活 MenuTools。
        do {
            try windowService.apply(layout)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func apply(_ preset: WindowLayoutPreset) {
        do {
            try windowService.apply(preset)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
