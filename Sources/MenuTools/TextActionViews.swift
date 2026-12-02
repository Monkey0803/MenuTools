import AppKit
import ApplicationServices
import Observation
import SwiftUI

enum TextActionToolbarItem: Equatable {
    case builtin(TextBuiltinAction)
    case custom(TextCustomAction)

    var title: String {
        switch self {
        case .builtin(let action):
            let localized = L(action.titleKey)
            return localized == action.titleKey ? action.rawValue.capitalized : localized
        case .custom(let action): return action.title
        }
    }

    var symbol: String {
        switch self {
        case .builtin(let action): action.symbol
        case .custom: "chevron.left.forwardslash.chevron.right"
        }
    }

    /// 大小写转换使用字母形态表达结果，避免四个操作共用同一枚图标。
    var iconLetters: String? {
        switch self {
        case .builtin(.uppercase): "AA"
        case .builtin(.lowercase): "aa"
        case .builtin(.titleCase): "Aa"
        case .builtin(.camelCase): "aA"
        default: nil
        }
    }

    var badge: String? {
        switch self {
        case .builtin(.translate), .builtin(.summarize), .builtin(.rewrite): "AI"
        case .custom(let action):
            switch action.kind {
            case .url: "URL"
            case .shell: "SH"
            case .appleScript: "AS"
            case .javaScript: "JS"
            }
        default: nil
        }
    }
}

private struct TextActionIcon: View {
    let item: TextActionToolbarItem

    var body: some View {
        Group {
            if let letters = item.iconLetters {
                Text(letters)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(-1)
            } else {
                Image(systemName: item.symbol)
                    .font(.system(size: 12, weight: .medium))
            }
        }
        .frame(width: 17, height: 17)
        .accessibilityHidden(true)
    }
}

enum TextActionPopupLayout {
    static let maxInlineActions = 6

    static func visibleActions(_ actions: [TextActionToolbarItem]) -> [TextActionToolbarItem] {
        guard actions.count > maxInlineActions else { return actions }
        let preferred: Set<TextBuiltinAction> = [.copy, .cut, .paste, .translate, .summarize, .rewrite]
        let calendar = actions.filter { $0 == .builtin(.calendar) }
        let primary = actions.filter {
            if case .builtin(let action) = $0 { return preferred.contains(action) }
            return false
        }
        return Array((calendar + primary + actions.filter { !calendar.contains($0) && !primary.contains($0) }).prefix(maxInlineActions))
    }

    static func hasOverflow(_ actions: [TextActionToolbarItem]) -> Bool {
        actions.count > maxInlineActions
    }

    static func buttonWidth(for action: TextActionToolbarItem) -> CGFloat {
        let titleWidth = action.title.reduce(CGFloat.zero) { width, character in
            width + (character.unicodeScalars.allSatisfy(\.isASCII) ? 6.5 : 11)
        }
        return min(136, max(56, titleWidth + 34))
    }

    static func toolbarSize(actions: [TextActionToolbarItem]) -> CGSize {
        let buttonsWidth = actions.reduce(CGFloat.zero) { $0 + buttonWidth(for: $1) }
        return CGSize(width: max(64, 42 + buttonsWidth), height: 40)
    }

    static let searchSize = CGSize(width: PopupMetrics.searchPanelContentWidth,
                                   height: PopupMetrics.searchPaletteMinHeight)
    static let searchGap: CGFloat = 8
    static let resultSize = CGSize(width: 380, height: 282)

    /// AX 的屏幕原点在菜单栏主屏左上角，AppKit 的原点在同一主屏左下角。
    static func appKitSelectionRect(_ bounds: CGRect, mainScreenMaxY: CGFloat) -> CGRect? {
        guard bounds.minX.isFinite, bounds.minY.isFinite,
              bounds.width.isFinite, bounds.height.isFinite,
              bounds.width > 0, bounds.height > 0 else { return nil }
        return CGRect(x: bounds.minX, y: mainScreenMaxY - bounds.maxY,
                      width: bounds.width, height: bounds.height)
    }

    static func screenIndex(for selection: CGRect, frames: [CGRect]) -> Int? {
        let intersections = frames.enumerated().map { ($0.offset, $0.element.intersection(selection)) }
        return intersections.filter { !$0.1.isNull && !$0.1.isEmpty }
            .max { $0.1.width * $0.1.height < $1.1.width * $1.1.height }?.0
    }

    static func origin(near anchor: CGPoint, size: CGSize, visibleFrame: CGRect) -> CGPoint {
        PopupPositioner.placeNearReleasePoint(
            releasePoint: anchor, popupSize: size, screenBounds: visibleFrame,
            alignment: .left, verticalPosition: .below
        ).origin
    }

    /// 搜索卡片沿操作条展开，保留操作条原来的屏幕位置。
    static func searchPlacement(toolbarFrame: CGRect, visibleFrame: CGRect) -> (frame: CGRect, paletteAbove: Bool) {
        let width = max(toolbarFrame.width, searchSize.width)
        let height = toolbarFrame.height + searchGap + searchSize.height
        let spaceBelow = toolbarFrame.minY - visibleFrame.minY
        let spaceAbove = visibleFrame.maxY - toolbarFrame.maxY
        let above = spaceBelow < searchSize.height + searchGap && spaceAbove > spaceBelow
        let proposedY = above ? toolbarFrame.minY : toolbarFrame.maxY - height
        let x = PopupPositioner.centeredX(releaseX: toolbarFrame.midX, width: width,
                                          screenBounds: visibleFrame)
        let y = min(max(proposedY, visibleFrame.minY), visibleFrame.maxY - height)
        return (CGRect(x: x, y: y, width: width, height: height), above)
    }
}

enum TextActionPopupMode { case toolbar, search, result }

@MainActor
@Observable
final class TextActionPanelController {
    static let shared = TextActionPanelController()
    private(set) var mode: TextActionPopupMode = .toolbar
    private(set) var inlineActions: [TextActionToolbarItem] = []
    private(set) var paletteAbove = false
    @ObservationIgnored private var panel: PopupPanel?
    @ObservationIgnored private var anchor = CGPoint.zero
    @ObservationIgnored private var visibleFrame = CGRect.zero
    @ObservationIgnored private var toolbarFrame = CGRect.zero

    private var contentVisibleFrame: CGRect {
        visibleFrame.insetBy(dx: PopupMetrics.popupShadowInset, dy: PopupMetrics.popupShadowInset)
    }

    func show(near accessibilityBounds: CGRect?, focusSearch: Bool) {
        let panel = makePanel()
        let screens = NSScreen.screens
        let mainScreen = screens.first { $0.screenshotDisplayID == CGMainDisplayID() } ?? NSScreen.main
        if let accessibilityBounds, let mainScreen,
           let selection = TextActionPopupLayout.appKitSelectionRect(accessibilityBounds, mainScreenMaxY: mainScreen.frame.maxY),
           let index = TextActionPopupLayout.screenIndex(for: selection, frames: screens.map(\.frame)) {
            visibleFrame = screens[index].visibleFrame
            anchor = CGPoint(x: selection.maxX, y: selection.minY)
        } else {
            anchor = NSEvent.mouseLocation
            visibleFrame = (screens.first { $0.frame.contains(anchor) } ?? mainScreen)?.visibleFrame ?? .zero
        }
        if let context = TextActionService.shared.context {
            let settings = TextActionService.shared.settings
            let actions = settings.visibleBuiltins(query: "", context: context).map(TextActionToolbarItem.builtin)
                + settings.customActions.filter { $0.isEnabled && !context.text.isEmpty }.map(TextActionToolbarItem.custom)
            inlineActions = TextActionPopupLayout.visibleActions(actions)
        } else {
            inlineActions = []
        }
        mode = focusSearch ? .search : .toolbar
        let toolbarSize = TextActionPopupLayout.toolbarSize(actions: inlineActions)
        toolbarFrame = CGRect(origin: TextActionPopupLayout.origin(near: anchor, size: toolbarSize, visibleFrame: contentVisibleFrame), size: toolbarSize)
        panel.allowsKey = focusSearch
        resizePanel()
        if focusSearch { panel.makeKeyAndOrderFront(nil) }
        else {
            panel.makeFirstResponder(nil)
            panel.orderFrontRegardless()
        }
    }

    func hide() {
        panel?.orderOut(nil)
        panel?.allowsKey = false
    }

    func showSearch() {
        mode = .search
        panel?.allowsKey = true
        resizePanel()
        panel?.makeKeyAndOrderFront(nil)
    }

    func showResult() {
        mode = .result
        panel?.allowsKey = true
        resizePanel()
        panel?.makeKeyAndOrderFront(nil)
    }

    private func resizePanel() {
        guard let panel else { return }
        panel.heightCap = visibleFrame.height
        let inset = PopupMetrics.popupShadowInset
        switch mode {
        case .toolbar:
            panel.setFrame(toolbarFrame.insetBy(dx: -inset, dy: -inset), display: true)
        case .search:
            let placement = TextActionPopupLayout.searchPlacement(toolbarFrame: toolbarFrame, visibleFrame: contentVisibleFrame)
            paletteAbove = placement.paletteAbove
            panel.setFrame(placement.frame.insetBy(dx: -inset, dy: -inset), display: true)
        case .result:
            let size = TextActionPopupLayout.resultSize
            let contentFrame = CGRect(origin: TextActionPopupLayout.origin(near: anchor, size: size,
                                                                           visibleFrame: contentVisibleFrame), size: size)
            panel.setFrame(contentFrame.insetBy(dx: -inset, dy: -inset), display: true)
        }
    }

    private func makePanel() -> PopupPanel {
        if let panel { return panel }
        let panel = PopupPanel()
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.contentView = PopupPanel.ContentView(
            rootView: AnyView(TextActionPopupView().padding(PopupMetrics.popupShadowInset))
        )
        self.panel = panel
        return panel
    }
}

private struct TextActionPopupView: View {
    @State private var service = TextActionService.shared
    @State private var presentation = TextActionPanelController.shared
    @State private var query = ""
    @State private var selectedIndex = 0
    @State private var resultTitle = ""
    @FocusState private var searchFocused: Bool

    private typealias Choice = TextActionToolbarItem

    private var builtinActions: [TextBuiltinAction] {
        guard let context = service.context else { return [] }
        return service.settings.visibleBuiltins(query: query, context: context)
    }

    private var customActions: [TextCustomAction] {
        guard service.context?.text.isEmpty == false else { return [] }
        return service.settings.customActions.filter {
            $0.isEnabled && (query.isEmpty || $0.title.localizedStandardContains(query))
        }
    }

    private var choices: [Choice] {
        builtinActions.map(Choice.builtin) + customActions.map(Choice.custom)
    }

    private var toolbarChoices: [Choice] {
        guard let context = service.context else { return [] }
        return service.settings.visibleBuiltins(query: "", context: context).map(Choice.builtin)
            + service.settings.customActions.filter { $0.isEnabled && !context.text.isEmpty }.map(Choice.custom)
    }

    private var inlineChoices: [Choice] {
        TextActionPopupLayout.visibleActions(toolbarChoices)
    }

    var body: some View {
        Group {
            switch presentation.mode {
            case .toolbar: toolbar.popupSurface(cornerRadius: PopupMetrics.popupCornerRadius)
            case .search: searchComposite
            case .result: resultCard.popupSurface(cornerRadius: PopupMetrics.cardCornerRadius)
            }
        }
        .onExitCommand { presentation.hide() }
        .onChange(of: service.searchActivation) { _, _ in
            query = ""
            selectedIndex = 0
            searchFocused = true
        }
        .onChange(of: presentation.mode) { _, mode in
            searchFocused = mode == .search
        }
        .onChange(of: query) { _, _ in selectedIndex = 0 }
    }

    private var searchComposite: some View {
        VStack(spacing: TextActionPopupLayout.searchGap) {
            if presentation.paletteAbove { searchPalette.popupSurface(cornerRadius: PopupMetrics.searchCornerRadius) }
            toolbar.popupSurface(cornerRadius: PopupMetrics.popupCornerRadius)
            if !presentation.paletteAbove { searchPalette.popupSurface(cornerRadius: PopupMetrics.searchCornerRadius) }
        }
        .frame(width: max(TextActionPopupLayout.searchSize.width,
                          TextActionPopupLayout.toolbarSize(actions: inlineChoices).width),
               height: TextActionPopupLayout.searchSize.height + TextActionPopupLayout.searchGap + 40)
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            Button { presentation.showSearch() } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 29, height: 30)
            }
            .focusable(false)
            .help(L("textAction.search"))
            Rectangle().fill(.primary.opacity(0.12)).frame(width: 1, height: 18)
            ForEach(Array(inlineChoices.enumerated()), id: \.offset) { entry in
                Button { perform(entry.element) } label: {
                    HStack(spacing: 5) {
                        TextActionIcon(item: entry.element)
                        Text(entry.element.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    }
                    .frame(width: TextActionPopupLayout.buttonWidth(for: entry.element), height: 30)
                }
                .focusable(false)
                .help(entry.element.title)
                .accessibilityLabel(entry.element.title)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6)
        .frame(width: TextActionPopupLayout.toolbarSize(actions: inlineChoices).width,
               height: TextActionPopupLayout.toolbarSize(actions: inlineChoices).height)
    }

    private var searchPalette: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("textAction.search"), text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onSubmit { performSelected() }
                Text("esc").font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.primary.opacity(0.14)))
            }
            .font(.system(size: 13))
            .padding(.horizontal, 14).frame(height: 43)
            Rectangle().fill(.primary.opacity(0.1)).frame(height: 1)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(choices.enumerated()), id: \.offset) { entry in
                        Button { perform(entry.element) } label: {
                            HStack(spacing: 10) {
                                TextActionIcon(item: entry.element)
                                Text(entry.element.title).lineLimit(1)
                                if let badge = entry.element.badge {
                                    Text(badge)
                                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                                        .foregroundStyle(selectedIndex == entry.offset ? Color.white.opacity(0.8) : Color.accentColor)
                                }
                                Spacer()
                                if selectedIndex == entry.offset {
                                    Text("↵")
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                        .foregroundStyle(Color.white.opacity(0.8))
                                }
                            }
                            .font(.system(size: 13))
                            .padding(.horizontal, 10)
                            .frame(height: PopupMetrics.searchResultRowHeight)
                            .foregroundStyle(selectedIndex == entry.offset ? Color.white : Color.primary)
                            .background(selectedIndex == entry.offset ? Color.accentColor : Color.clear,
                                        in: RoundedRectangle(cornerRadius: PopupMetrics.searchRowCornerRadius))
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in if hovering { selectedIndex = entry.offset } }
                    }
                }
                .padding(5)
            }
            .onMoveCommand { direction in
                switch direction {
                case .down: selectedIndex = min(selectedIndex + 1, max(choices.count - 1, 0))
                case .up: selectedIndex = max(selectedIndex - 1, 0)
                default: break
                }
            }
        }
        .frame(width: TextActionPopupLayout.searchSize.width, height: TextActionPopupLayout.searchSize.height)
    }

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button { presentation.showSearch() } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain)
                    .help(L("textAction.search"))
                Image(systemName: "sparkles").foregroundStyle(.tint)
                Text(resultTitle.isEmpty ? L("textAction.title") : resultTitle).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { presentation.hide() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).frame(height: 46)
            Rectangle().fill(.primary.opacity(0.1)).frame(height: 1)
            Group {
                if service.isBusy {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let result = service.result {
                    ScrollView {
                        Text(result).font(.system(size: 13)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    }
                } else if let error = service.error {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(error).foregroundStyle(.red)
                        if service.needsAIConfiguration {
                            Button(L("textAction.aiSettings")) { MenuBarStatusItemController.shared.showSettings(.translation) }
                        }
                    }
                    .font(.system(size: 13)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(16)
                } else {
                    Spacer()
                }
            }
            Rectangle().fill(.primary.opacity(0.1)).frame(height: 1)
            HStack(spacing: 8) {
                if !service.canReplace {
                    Text(L("textAction.error.replaceUnavailable"))
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button(L("textAction.copyResult"), action: service.copyResult)
                    .disabled(service.result == nil)
                Button(L("textAction.replace"), action: service.replaceResult)
                    .buttonStyle(.borderedProminent)
                    .disabled(service.result == nil || !service.canReplace)
            }
            .controlSize(.small)
            .padding(.horizontal, 12).frame(height: 48)
        }
        .frame(width: TextActionPopupLayout.resultSize.width, height: TextActionPopupLayout.resultSize.height)
    }

    private func performSelected() {
        guard choices.indices.contains(selectedIndex) else { return }
        perform(choices[selectedIndex])
    }

    private func perform(_ choice: Choice) {
        resultTitle = choice.title
        switch choice {
        case .builtin(let action):
            service.perform(action)
            if action == .calendar {
                if service.error != nil { presentation.showResult() }
            } else if ![.copy, .cut, .paste, .search].contains(action) {
                presentation.showResult()
            }
        case .custom(let action):
            service.perform(action)
            if action.kind != .url { presentation.showResult() }
        }
    }
}

struct TextActionSettingsView: View {
    @State private var service = TextActionService.shared
    @AppStorage("textActions.calendarProvider") private var calendarProvider = OpenClipCalendarProvider.native.rawValue
    @State private var capturedShortcut: GlobalShortcut?
    @State private var isRecording = false
    @State private var title = ""
    @State private var kind: TextCustomActionKind = .url
    @State private var source = ""
    @State private var editingID: UUID?
    @State private var excludedApp = ""
    @State private var message: String?

    var body: some View {
        Form {
            Section(L("textAction.title")) {
                Toggle(L("textAction.autoShow"), isOn: Binding(
                    get: { service.settings.autoShow },
                    set: { enabled in update { $0.autoShow = enabled } }
                ))
                AccessibilityPermissionNotice(
                    isTrusted: service.isAccessibilityTrusted,
                    refresh: service.refreshAccessibilityPermission
                )
                HStack {
                    Text(service.shortcut?.displayName ?? L("settings.unset"))
                    Spacer()
                    if let capturedShortcut { Button(L("textAction.saveShortcut")) { saveShortcut(capturedShortcut) } }
                    Button(isRecording ? L("settings.recording") : L("textAction.recordShortcut")) { isRecording.toggle() }
                    if service.shortcut != nil { Button(L("textAction.clearShortcut")) { try? service.setShortcut(nil) } }
                }
                if let message { Text(message).font(.caption).foregroundStyle(.red) }
            }
            Section(L("textAction.builtins")) {
                ForEach(TextBuiltinAction.allCases, id: \.self) { action in
                    HStack {
                        Toggle(L(action.titleKey), isOn: Binding(
                            get: { !service.settings.disabledBuiltins.contains(action) },
                            set: { enabled in update { if enabled { $0.disabledBuiltins.remove(action) } else { $0.disabledBuiltins.insert(action) } } }
                        ))
                        Button { move(action, by: -1) } label: { Image(systemName: "arrow.up") }
                        Button { move(action, by: 1) } label: { Image(systemName: "arrow.down") }
                    }
                }
                Picker(L("textAction.calendarDestination"), selection: $calendarProvider) {
                    ForEach(OpenClipCalendarProvider.allCases, id: \.self) { provider in
                        Text(L(provider.titleKey)).tag(provider.rawValue)
                    }
                }
            }
            Section(L("textAction.custom")) {
                ForEach(service.settings.customActions) { action in
                    HStack {
                        Toggle(action.title, isOn: Binding(
                            get: { action.isEnabled },
                            set: { enabled in update { if let index = $0.customActions.firstIndex(where: { $0.id == action.id }) { $0.customActions[index].isEnabled = enabled } } }
                        ))
                        Button { edit(action) } label: { Image(systemName: "pencil") }
                        Button { moveCustom(action, by: -1) } label: { Image(systemName: "arrow.up") }
                        Button { moveCustom(action, by: 1) } label: { Image(systemName: "arrow.down") }
                        Button { update { $0.customActions.removeAll { $0.id == action.id } } } label: { Image(systemName: "trash") }
                    }
                }
                TextField(L("textAction.actionName"), text: $title)
                Picker(L("textAction.actionKind"), selection: $kind) {
                    ForEach(TextCustomActionKind.allCases, id: \.self) { kind in Text(L(kind.titleKey)).tag(kind) }
                }
                TextField(L("textAction.actionSource"), text: $source, axis: .vertical).lineLimit(3...7)
                Button(L("textAction.saveAction"), action: saveAction)
            }
            Section(L("textAction.excludedApps")) {
                ForEach(service.settings.excludedBundleIDs.sorted(), id: \.self) { id in
                    HStack { Text(id); Spacer(); Button { update { $0.excludedBundleIDs.remove(id) } } label: { Image(systemName: "trash") } }
                }
                HStack {
                    TextField(L("textAction.bundleID"), text: $excludedApp)
                    Button(L("textAction.add")) {
                        let id = excludedApp.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !id.isEmpty else { return }
                        update { $0.excludedBundleIDs.insert(id) }
                        excludedApp = ""
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .overlay {
            GlobalShortcutCaptureView(isRecording: isRecording) { shortcut in
                isRecording = false
                capturedShortcut = shortcut
            }.frame(width: 1, height: 1)
        }
    }

    private func update(_ mutate: (inout TextActionSettings) -> Void) {
        var next = service.settings
        mutate(&next)
        do { try service.updateSettings(next); message = nil }
        catch { message = error.localizedDescription }
    }

    private func move(_ action: TextBuiltinAction, by offset: Int) {
        update { settings in
            guard let index = settings.builtinOrder.firstIndex(of: action),
                  settings.builtinOrder.indices.contains(index + offset) else { return }
            settings.builtinOrder.swapAt(index, index + offset)
        }
    }

    private func saveShortcut(_ shortcut: GlobalShortcut) {
        do { try service.setShortcut(shortcut); capturedShortcut = nil; message = nil }
        catch { message = error.localizedDescription }
    }

    private func edit(_ action: TextCustomAction) {
        editingID = action.id
        title = action.title
        kind = action.kind
        source = action.source
    }

    private func saveAction() {
        let action = TextCustomAction(id: editingID ?? UUID(), title: title, kind: kind, source: source)
        update { settings in
            if let index = settings.customActions.firstIndex(where: { $0.id == action.id }) {
                settings.customActions[index] = action
            } else {
                settings.customActions.append(action)
            }
        }
        if message == nil { title = ""; source = ""; editingID = nil }
    }

    private func moveCustom(_ action: TextCustomAction, by offset: Int) {
        update { settings in
            guard let index = settings.customActions.firstIndex(where: { $0.id == action.id }),
                  settings.customActions.indices.contains(index + offset) else { return }
            settings.customActions.swapAt(index, index + offset)
        }
    }
}
