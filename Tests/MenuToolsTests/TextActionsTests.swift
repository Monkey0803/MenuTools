import AppKit
import Foundation
import Testing
@testable import MenuTools

@Test("选区操作条保持紧凑，展开面板在屏幕边缘仍可见")
func textActionPopupPresentationGeometry() {
    let toolbar = TextActionPopupLayout.toolbarSize(actions: [.builtin(.copy), .builtin(.translate), .builtin(.rewrite)])
    #expect(toolbar.height <= 44)
    #expect(toolbar.width < 320)
    #expect(TextActionPopupLayout.searchSize.height > toolbar.height)
    #expect(TextActionPopupLayout.searchSize.width == PopupMetrics.searchPanelContentWidth)
    #expect(TextActionPopupLayout.searchSize.height == PopupMetrics.searchPaletteMinHeight)
    #expect(TextActionPopupLayout.resultSize.height > toolbar.height)

    let visible = CGRect(x: 0, y: 0, width: 800, height: 600)
    let bottom = TextActionPopupLayout.origin(near: CGPoint(x: 790, y: 12), size: toolbar, visibleFrame: visible)
    #expect(bottom.x + toolbar.width <= visible.maxX)
    #expect(bottom.y >= visible.minY)
    let top = TextActionPopupLayout.origin(near: CGPoint(x: 10, y: 580), size: toolbar, visibleFrame: visible)
    #expect(top.x >= visible.minX)
    #expect(top.y + toolbar.height <= visible.maxY)
}

@Test("展开搜索时操作条保持在原处，搜索卡片贴近操作条并避开屏幕边缘")
func textActionSearchKeepsToolbarPosition() {
    let visible = CGRect(x: 0, y: 0, width: 800, height: 600)
    let bar = CGRect(x: 240, y: 410, width: 280, height: 40)
    let lower = TextActionPopupLayout.searchPlacement(toolbarFrame: bar, visibleFrame: visible)
    #expect(!lower.paletteAbove)
    #expect(lower.frame.maxY == bar.maxY)
    #expect(lower.frame.minY < bar.minY)
    #expect(lower.frame.midX == bar.midX)

    let bottomBar = CGRect(x: 240, y: 12, width: 280, height: 40)
    let upper = TextActionPopupLayout.searchPlacement(toolbarFrame: bottomBar, visibleFrame: visible)
    #expect(upper.paletteAbove)
    #expect(upper.frame.minY == bottomBar.minY)
    #expect(upper.frame.maxY <= visible.maxY)
}

@Test("选区坐标以菜单栏主屏为基准，并由选区决定所在显示器")
func textActionPopupFollowsSelectionAcrossScreens() {
    let main = CGRect(x: 0, y: 0, width: 800, height: 600)
    let right = CGRect(x: 800, y: 120, width: 800, height: 600)
    let axBounds = CGRect(x: 1140, y: 180, width: 80, height: 18)
    let selection = TextActionPopupLayout.appKitSelectionRect(axBounds, mainScreenMaxY: main.maxY)
    #expect(selection == CGRect(x: 1140, y: 402, width: 80, height: 18))
    #expect(TextActionPopupLayout.screenIndex(for: selection!, frames: [main, right]) == 1)
    let origin = TextActionPopupLayout.origin(
        near: CGPoint(x: selection!.maxX, y: selection!.minY),
        size: TextActionPopupLayout.toolbarSize(actions: [.builtin(.copy), .builtin(.translate), .builtin(.rewrite)]),
        visibleFrame: right
    )
    #expect(origin.x >= right.minX)
    #expect(origin.x < right.maxX)
    #expect(origin.y < selection!.minY)
}

@Test("OpenClip 定位算法随选区方向放置弹窗并限制在屏幕内")
func textActionOpenClipPositioner() {
    let screen = CGRect(x: 0, y: 0, width: 800, height: 600)
    let size = CGSize(width: 300, height: 44)
    let below = PopupPositioner.placeNearReleasePoint(
        releasePoint: CGPoint(x: 400, y: 300), mouseDownPoint: CGPoint(x: 400, y: 360),
        popupSize: size, screenBounds: screen
    )
    #expect(below.maxY < 300)
    let flipped = PopupPositioner.placeNearReleasePoint(
        releasePoint: CGPoint(x: 790, y: 16), mouseDownPoint: CGPoint(x: 790, y: 90),
        popupSize: size, screenBounds: screen
    )
    #expect(flipped.minY > 16)
    #expect(flipped.maxX <= screen.maxX)
}

@Test("文本操作条实际使用移植的 OpenClip 定位算法")
func textActionToolbarUsesOpenClipPositioner() {
    let screen = CGRect(x: 0, y: 0, width: 800, height: 600)
    let anchor = CGPoint(x: 400, y: 300)
    let size = CGSize(width: 280, height: 40)
    let expected = PopupPositioner.placeNearReleasePoint(
        releasePoint: anchor, popupSize: size, screenBounds: screen,
        alignment: .left, verticalPosition: .below
    )
    #expect(TextActionPopupLayout.origin(near: anchor, size: size, visibleFrame: screen) == expected.origin)
}

@Test("移植的面板只让卡片内容区域接收点击")
@MainActor
func textActionOpenClipPanelShadowRing() {
    let bounds = CGRect(x: 0, y: 0, width: 200, height: 120)
    #expect(!PopupPanel.ContentView.isInsideClickableRegion(point: CGPoint(x: 2, y: 60), bounds: bounds))
    #expect(PopupPanel.ContentView.isInsideClickableRegion(point: CGPoint(x: 100, y: 60), bounds: bounds))
}

@Test("少量文本操作全部直接显示，超出容量仍可通过搜索找到")
func textActionToolbarShowsAllShortLists() {
    let short: [TextActionToolbarItem] = [
        .builtin(.copy), .builtin(.translate), .builtin(.summarize), .builtin(.rewrite)
    ]
    #expect(TextActionPopupLayout.visibleActions(short) == short)
    #expect(!TextActionPopupLayout.hasOverflow(short))
    let custom = TextCustomAction(id: UUID(), title: "自定义", kind: .url, source: "https://example.com/{query}")
    #expect(TextActionPopupLayout.visibleActions(short + [.custom(custom)]).last == .custom(custom))

    let many = TextBuiltinAction.allCases.filter { $0 != .calendar }.map(TextActionToolbarItem.builtin)
    let shown = TextActionPopupLayout.visibleActions(many)
    #expect(shown.count == 6)
    #expect(shown.contains(.builtin(.translate)))
    #expect(shown.contains(.builtin(.summarize)))
    #expect(shown.contains(.builtin(.rewrite)))
    #expect(TextActionPopupLayout.hasOverflow(many))
    #expect(TextActionPopupLayout.toolbarSize(actions: shown).width < 500)
}

@Test("带图标的动作按钮为较长标题预留宽度")
func textActionToolbarIconLabelWidths() {
    let copy = TextActionToolbarItem.builtin(.copy)
    let search = TextActionToolbarItem.builtin(.search)
    #expect(copy.symbol == "doc.on.doc")
    #expect(search.symbol == "magnifyingglass")
    #expect(TextActionPopupLayout.buttonWidth(for: search) > TextActionPopupLayout.buttonWidth(for: copy))
    #expect(TextActionPopupLayout.toolbarSize(actions: [copy, search]).width >
            TextActionPopupLayout.toolbarSize(actions: [copy]).width)
}

@Test("四种大小写格式使用可区分的字母图标")
func textActionCaseFormatIconsAreDistinct() {
    #expect(TextActionToolbarItem.builtin(.uppercase).iconLetters == "AA")
    #expect(TextActionToolbarItem.builtin(.lowercase).iconLetters == "aa")
    #expect(TextActionToolbarItem.builtin(.titleCase).iconLetters == "Aa")
    #expect(TextActionToolbarItem.builtin(.camelCase).iconLetters == "aA")
    #expect(TextActionToolbarItem.builtin(.copy).iconLetters == nil)
}

@Test("搜索列表区分 AI 与自定义动作类型")
func textActionSearchBadges() {
    #expect(TextActionToolbarItem.builtin(.summarize).badge == "AI")
    #expect(TextActionToolbarItem.builtin(.copy).badge == nil)
    let script = TextCustomAction(id: UUID(), title: "处理", kind: .javaScript, source: "console.log(input)")
    #expect(TextActionToolbarItem.custom(script).badge == "JS")
}

@Test("文本操作只显示适用于当前上下文的动作")
func textActionsFilterContext() {
    let actions = TextActionCatalog.available(in: TextActionContext(text: "hello", isLiveSelection: false, isEditable: false))
    #expect(actions.contains(.uppercase))
    #expect(!actions.contains(.cut))
    #expect(!actions.contains(.paste))
    #expect(!actions.contains(.calculate))
    #expect(TextActionCatalog.available(in: TextActionContext(text: "2 + 3", isLiveSelection: true, isEditable: true)).contains(.calculate))
    #expect(TextActionCatalog.available(in: TextActionContext(text: "", isLiveSelection: false, isEditable: true)).contains(.paste))
}

@Test("日期选区显示添加日历动作，普通文字不显示且动作优先出现在操作条")
func textActionCalendarAppearsForDates() {
    let date = TextActionContext(text: "2026年10月1日", isLiveSelection: true, isEditable: true)
    #expect(TextActionCatalog.available(in: date).contains(.calendar))
    #expect(!TextActionCatalog.available(in: .init(text: "hello world", isLiveSelection: true, isEditable: true)).contains(.calendar))
    let shown = TextActionPopupLayout.visibleActions(TextBuiltinAction.allCases.map(TextActionToolbarItem.builtin))
    #expect(shown.contains(.builtin(.calendar)))
}

@Test("日历草稿把纯日期作为全天事件，并转义选区文字")
func textActionCalendarAllDayDraft() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let draft = try #require(TextActionCalendarDraft.make(from: "会议,准备;资料\\清单\n2026年10月1日", calendar: calendar))
    #expect(draft.isAllDay)
    let content = draft.icsContent(identifier: "test", createdAt: Date(timeIntervalSince1970: 0))
    #expect(content.contains("DTSTART;VALUE=DATE:20261001\r\n"))
    #expect(content.contains("DTEND;VALUE=DATE:20261002\r\n"))
    #expect(content.contains("SUMMARY:会议\\,准备\\;资料\\\\清单\\n2026年10月1日"))
    #expect(TextActionCalendarDraft.make(from: "只是普通文字", calendar: calendar) == nil)
}

@Test("带时刻的日期生成一小时事件，跨日历行不会截断文字")
func textActionCalendarTimedDraft() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    let title = "讨论项目安排与下一步工作。" + String(repeating: "会议", count: 30) + " 2026年10月1日 14:30"
    let draft = try #require(TextActionCalendarDraft.make(from: title, calendar: calendar))
    #expect(!draft.isAllDay)
    #expect(draft.end.timeIntervalSince(draft.start) == 3600)
    let content = draft.icsContent(identifier: "timed", createdAt: Date(timeIntervalSince1970: 0))
    #expect(content.contains("DTSTART:20261001T063000Z"))
    #expect(content.contains("DTEND:20261001T073000Z"))
    #expect(content.replacingOccurrences(of: "\r\n ", with: "").contains("SUMMARY:"))
    #expect(content.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
}

@Test("待确认日历草稿只允许当前用户读取")
func textActionCalendarDraftFileIsPrivate() throws {
    let draft = try #require(TextActionCalendarDraft.make(from: "2026年10月1日"))
    let url = try draft.writeTemporaryFile()
    defer { try? FileManager.default.removeItem(at: url) }
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let permissions = try #require(attributes[.posixPermissions] as? NSNumber)
    #expect(permissions.intValue & 0o077 == 0)
    #expect(try String(contentsOf: url, encoding: .utf8).contains("BEGIN:VCALENDAR"))
}

@Test("移植的 OpenClip 日历动作支持原版的目标日历")
func textActionOpenClipCalendarProviders() throws {
    let selected = "2026年10月1日 14:30"
    let google = try OpenClipCalendarAction(provider: .google).destination(for: selected)
    #expect(google.host == "calendar.google.com")
    #expect(URLComponents(url: google, resolvingAgainstBaseURL: false)?.queryItems?
        .first(where: { $0.name == "text" })?.value == selected)
    let fantastical = try OpenClipCalendarAction(provider: .fantastical).destination(for: selected)
    #expect(fantastical.scheme == "x-fantastical3")
    let native = try OpenClipCalendarAction(provider: .native).destination(for: selected)
    defer { try? FileManager.default.removeItem(at: native) }
    #expect(native.pathExtension == "ics")
    #expect(FileManager.default.fileExists(atPath: native.path))
}

@Test("文本转换与算式求值")
func textActionsTransform() {
    #expect(TextActionCatalog.transform("hello world", using: .uppercase) == "HELLO WORLD")
    #expect(TextActionCatalog.transform("hello world", using: .camelCase) == "helloWorld")
    #expect(TextActionCatalog.transform("2 + 3 * 4", using: .calculate) == "14")
    #expect(TextActionCatalog.transform("hello", using: .calculate) == nil)
}

@Test("自定义动作拒绝危险或缺失配置")
func textActionsValidateCustomActions() throws {
    #expect(throws: TextActionValidationError.self) {
        try TextCustomAction(id: UUID(), title: "Bad", kind: .url, source: "javascript:alert(1)").validated()
    }
    #expect(throws: TextActionValidationError.self) {
        try TextCustomAction(id: UUID(), title: "Empty", kind: .shell, source: " ").validated()
    }
    let action = try TextCustomAction(id: UUID(), title: "Search", kind: .url, source: "https://example.com/?q={query}").validated()
    #expect(action.kind == .url)
}

@Test("搜索只返回标题匹配且已启用的动作")
func textActionsSearch() {
    let settings = TextActionSettings(disabledBuiltins: [.uppercase])
    #expect(!settings.visibleBuiltins(query: "UPPER", context: .init(text: "hello", isLiveSelection: true, isEditable: true)).contains(.uppercase))
    #expect(settings.visibleBuiltins(query: "lower", context: .init(text: "hello", isLiveSelection: true, isEditable: true)) == [.lowercase])
}

@Test("脚本通过标准输入接收文本，不进行命令拼接")
func textActionScriptReceivesInput() async throws {
    let action = TextCustomAction(id: UUID(), title: "Echo", kind: .shell, source: "cat")
    let output = try await TextActionScriptRunner.run(action, input: "hello; $(false)")
    #expect(output == "hello; $(false)")
}

@Test("超时脚本会被终止")
func textActionScriptTimesOut() async {
    let action = TextCustomAction(id: UUID(), title: "Sleep", kind: .shell, source: "sleep 2")
    do {
        _ = try await TextActionScriptRunner.run(action, input: "", timeout: 0.1)
        Issue.record("超时脚本不应成功")
    } catch TextActionRuntimeError.timedOut {
    } catch {
        Issue.record("意外错误：\(error)")
    }
}

@Test("新模块在首次安装和配置备份中默认关闭")
@MainActor
func textActionPluginDefaultsDisabled() {
    let manifest = BuiltInPluginCatalog.registrations().first { $0.manifest.id == .textActions }?.manifest
    #expect(manifest?.defaultEnabled == false)
    #expect(!BuiltInPluginConfiguration.defaultConfiguration.enabledPluginIDs.contains(.textActions))
}

@Test("统一快捷键冲突检查识别文本操作绑定")
@MainActor
func textActionShortcutConflict() {
    let shortcut = GlobalShortcut(keyCode: 8, modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)
    let context = ShortcutConflictContext(
        sceneBindings: [:], windowBindings: [:], appBindings: [:], screenshotBindings: [:],
        clipboardBinding: nil, appVolumeBinding: nil, excludingScene: nil, excludingWindow: nil,
        excludingAppPath: nil, excludingScreenshotMode: nil, excludingClipboard: false,
        excludingAppVolume: false, textActionBinding: shortcut
    )
    #expect(DefaultShortcutConflictChecker().conflict(for: shortcut, context: context) == .textActions)
}

@Test("临时复制恢复剪贴板中各项和各数据类型")
func textActionPasteboardRestoresAllTypes() {
    let board = NSPasteboard(name: NSPasteboard.Name("MenuTools-TextAction-\(UUID().uuidString)"))
    let first = NSPasteboardItem()
    first.setString("original", forType: .string)
    first.setData(Data([1, 2, 3]), forType: NSPasteboard.PasteboardType("example.binary"))
    board.writeObjects([first])
    let snapshot = TextActionPasteboardSnapshot.capture(board)
    board.clearContents()
    board.setString("temporary", forType: .string)
    snapshot.restore(to: board)
    #expect(board.pasteboardItems?.first?.string(forType: .string) == "original")
    #expect(board.pasteboardItems?.first?.data(forType: NSPasteboard.PasteboardType("example.binary")) == Data([1, 2, 3]))
    #expect(board.pasteboardItems?.first?.types.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) == true)
}

@Test("AI 动作复用翻译端点与模型，文字仅进入请求正文")
@MainActor
func textActionAIRequest() throws {
    let config = try TranslationAIConfiguration(endpoint: "https://example.com/v1", model: "test-model", apiKey: "test-key")
    let request = try TextActionAIClient.makeRequest("private text", action: .summarize, configuration: config, targetLanguage: .english)
    #expect(request.url?.absoluteString == "https://example.com/v1/chat/completions")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
    let payload = try #require(request.httpBody)
    let json = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
    #expect(json["model"] as? String == "test-model")
    #expect(String(data: payload, encoding: .utf8)?.contains("private text") == true)
    #expect(!request.url!.absoluteString.contains("private text"))
}

@Test("网址动作对选中文字进行单一参数编码")
func textActionURLTemplateEscapesQuery() {
    let url = TextActionURL.render("https://example.com/search?q={query}", text: "a&b=c#d")
    #expect(url?.absoluteString == "https://example.com/search?q=a%26b%3Dc%23d")
    #expect(TextActionURL.render("javascript:{query}", text: "hello") == nil)
}

@Test("操作设置保留排序、排除应用并拒绝重复自定义标识")
@MainActor
func textActionSettingsPersist() throws {
    let suite = "MenuTools-TextAction-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let service = TextActionService(defaults: defaults)
    var settings = service.settings
    settings.autoShow = false
    settings.builtinOrder.swapAt(0, 1)
    settings.excludedBundleIDs.insert("com.example.private")
    let custom = TextCustomAction(id: UUID(), title: "Lookup", kind: .url, source: "https://example.com/{query}")
    settings.customActions = [custom]
    try service.updateSettings(settings)
    #expect(TextActionService(defaults: defaults).settings == settings)
    settings.customActions.append(custom)
    #expect(throws: TextActionValidationError.duplicateID) { try service.updateSettings(settings) }
}

@Test("AppleScript 与 JavaScript 动作只通过参数接收文本")
func textActionOtherScriptRuntimes() async throws {
    let apple = TextCustomAction(id: UUID(), title: "AS", kind: .appleScript,
                                 source: "on run argv\nreturn item 1 of argv\nend run")
    #expect(try await TextActionScriptRunner.run(apple, input: "hello & world") == "hello & world")
    let js = TextCustomAction(id: UUID(), title: "JS", kind: .javaScript,
                              source: "function run(argv) { return argv[0].toUpperCase(); }")
    #expect(try await TextActionScriptRunner.run(js, input: "hello") == "HELLO")
}
