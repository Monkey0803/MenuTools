import AppKit
import ApplicationServices
import Foundation
import Observation

enum TextActionRuntimeError: LocalizedError {
    case noSelection, selectionChanged, replacementUnavailable, scriptFailed(String), timedOut, emptyResult

    var errorDescription: String? {
        switch self {
        case .noSelection: L("textAction.error.noSelection")
        case .selectionChanged: L("textAction.error.selectionChanged")
        case .replacementUnavailable: L("textAction.error.replaceUnavailable")
        case .scriptFailed(let message): message
        case .timedOut: L("textAction.error.timeout")
        case .emptyResult: L("textAction.error.emptyResult")
        }
    }
}

private struct TextSelectionSnapshot {
    let context: TextActionContext
    let element: AXUIElement?
}

struct TextActionPasteboardSnapshot {
    private let items: [[(NSPasteboard.PasteboardType, Data)]]

    static func capture(_ board: NSPasteboard) -> Self {
        Self(items: (board.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        })
    }

    func restore(to board: NSPasteboard) {
        board.clearContents()
        let restored = items.map { fields -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in fields { item.setData(data, forType: type) }
            item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
            return item
        }
        if !restored.isEmpty { board.writeObjects(restored) }
    }
}

/// 只在插件启用期间持有全局监听；面板关闭后选区上下文仍短暂保留给快捷键。
@MainActor
@Observable
final class TextActionService {
    static let shared = TextActionService()
    private static let settingsKey = "textActions.settings.v1"
    private static let shortcutKey = "textActions.shortcut.v1"

    private(set) var settings: TextActionSettings
    private(set) var shortcut: GlobalShortcut?
    private(set) var context: TextActionContext?
    private(set) var result: String?
    private(set) var error: String?
    private(set) var needsAIConfiguration = false
    private(set) var isBusy = false
    private(set) var isRunning = false
    private(set) var isAccessibilityTrusted = AXIsProcessTrusted()
    private(set) var searchActivation = 0
    private var selectedElement: AXUIElement?
    private var mouseMonitor: Any?
    private var keyMonitor: Any?
    private var localKeyMonitor: Any?
    private var activationObserver: NSObjectProtocol?
    private var generation = 0
    private var eventGate = ClipboardShortcutEventGate()
    var canReplace: Bool { context?.isLiveSelection == true && context?.isEditable == true && selectedElement != nil }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = defaults.data(forKey: Self.settingsKey).flatMap { try? JSONDecoder().decode(TextActionSettings.self, from: $0) } ?? .init()
        shortcut = defaults.data(forKey: Self.shortcutKey).flatMap { try? JSONDecoder().decode(GlobalShortcut.self, from: $0) }
    }

    private let defaults: UserDefaults

    func start() {
        guard !isRunning else { return }
        isAccessibilityTrusted = AXIsProcessTrusted()
        guard isAccessibilityTrusted else { return }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            Task { @MainActor [weak self] in self?.scheduleAutomaticRead() }
        }
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyUp) { [weak self] event in
            let key = event.keyCode
            let flags = GlobalShortcutCatalog.normalizedModifiers(event.modifierFlags)
            let timestamp = event.timestamp
            Task { @MainActor [weak self] in self?.handleKey(key, flags: flags, timestamp: timestamp) }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] event in
            let key = event.keyCode
            let flags = GlobalShortcutCatalog.normalizedModifiers(event.modifierFlags)
            let timestamp = event.timestamp
            Task { @MainActor [weak self] in self?.handleKey(key, flags: flags, timestamp: timestamp) }
            return event
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let pid = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            Task { @MainActor [weak self] in
                guard let self, self.context?.sourcePID != pid else { return }
                self.invalidateSelection()
            }
        }
        isRunning = true
    }

    func stop() {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        mouseMonitor = nil
        keyMonitor = nil
        localKeyMonitor = nil
        activationObserver = nil
        isRunning = false
        isAccessibilityTrusted = AXIsProcessTrusted()
        generation += 1
        eventGate.reset()
        invalidateSelection()
    }

    func refreshAccessibilityPermission() {
        let trusted = AXIsProcessTrusted()
        if !trusted && isRunning { stop() }
        isAccessibilityTrusted = trusted
        if trusted && BuiltInPluginManager.shared.isEnabled(.textActions) && !isRunning { start() }
    }

    func updateSettings(_ updated: TextActionSettings) throws {
        let validated = try updated.validated()
        settings = validated
        defaults.set(try JSONEncoder().encode(validated), forKey: Self.settingsKey)
    }

    func setShortcut(_ value: GlobalShortcut?) throws {
        if let value {
            guard value.modifiers & GlobalShortcutModifier.relevantMask != 0 else { throw GlobalShortcutError.modifierRequired }
            let conflict = DefaultShortcutConflictChecker().conflict(for: value, context: ShortcutConflictContext(
                sceneBindings: GlobalShortcutService.shared.bindings,
                windowBindings: WindowShortcutService.shared.bindings,
                appBindings: AppShortcutService.shared.bindings,
                screenshotBindings: ScreenshotShortcutService.shared.bindings,
                clipboardBinding: ClipboardShortcutService.shared.binding,
                appVolumeBinding: AppVolumeShortcutService.shared.binding,
                excludingScene: nil, excludingWindow: nil, excludingAppPath: nil,
                excludingScreenshotMode: nil, excludingClipboard: false, excludingAppVolume: false,
                excludingTextActions: true
            ))
            if let conflict {
                switch conflict {
                case .system: throw GlobalShortcutError.systemConflict
                case .otherApplication: throw GlobalShortcutError.otherApplicationConflict
                case .scene(let scene): throw GlobalShortcutError.conflict(scene)
                case .window(let layout): throw GlobalShortcutError.windowConflict(layout)
                case .windowPreset(let name): throw GlobalShortcutError.windowPresetConflict(name)
                case .windowManagement: throw GlobalShortcutError.windowManagementConflict
                case .app(let path): throw GlobalShortcutError.appConflict(path)
                case .screenshot: throw GlobalShortcutError.screenshotConflict
                case .clipboard: throw GlobalShortcutError.clipboardConflict
                case .appVolume: throw GlobalShortcutError.appVolumeConflict
                case .translation: throw GlobalShortcutError.translationConflict
                case .textActions: break
                }
            }
            shortcut = value
            defaults.set(try JSONEncoder().encode(value), forKey: Self.shortcutKey)
        } else {
            shortcut = nil
            defaults.removeObject(forKey: Self.shortcutKey)
        }
    }

    private func handleKey(_ key: UInt16, flags: UInt, timestamp: TimeInterval) {
        if let shortcut, shortcut.keyCode == key, shortcut.modifiers == flags {
            guard eventGate.accept(keyCode: key, modifiers: flags, timestamp: timestamp, isARepeat: false) else { return }
            Task { await showManually() }
            return
        }
        let isSelectionGesture = (flags & NSEvent.ModifierFlags.shift.rawValue != 0 && [123, 124, 125, 126, 0].contains(key))
            || (flags & NSEvent.ModifierFlags.command.rawValue != 0 && key == 0)
        if isSelectionGesture { scheduleAutomaticRead() }
    }

    private func scheduleAutomaticRead() {
        guard settings.autoShow, AXIsProcessTrusted() else { return }
        let expectedPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        generation += 1
        let token = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, self.isRunning, token == self.generation,
                  expectedPID == NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
            guard let selection = self.readAXSelection(), selection.context.isLiveSelection else {
                self.invalidateSelection()
                return
            }
            self.show(selection, manual: false)
        }
    }

    private func invalidateSelection() {
        generation += 1
        context = nil
        selectedElement = nil
        result = nil
        TextActionPanelController.shared.hide()
    }

    func showManually() async {
        guard isRunning else { return }
        if let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           settings.excludedBundleIDs.contains(bundleID) { return }
        if let selection = readAXSelection() {
            show(selection, manual: true)
            return
        }
        if let text = await copySelectionTemporarily() {
            let editContext = focusedEditableContext(text: text)
            show(TextSelectionSnapshot(context: .init(
                text: text, isLiveSelection: true,
                isEditable: editContext?.isEditable == true,
                sourcePID: editContext?.sourcePID
            ), element: nil), manual: true)
            return
        }
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        let editContext = focusedEditableContext(text: text)
        show(TextSelectionSnapshot(context: .init(
            text: text, isLiveSelection: false,
            isEditable: editContext?.isEditable == true,
            sourcePID: editContext?.sourcePID
        ), element: nil), manual: true)
    }

    private func show(_ selection: TextSelectionSnapshot, manual: Bool) {
        context = selection.context
        selectedElement = selection.element
        result = nil
        error = nil
        needsAIConfiguration = false
        TextActionPanelController.shared.show(near: selection.context.bounds, focusSearch: manual)
        if manual { searchActivation += 1 }
    }

    private func readAXSelection() -> TextSelectionSnapshot? {
        guard AXIsProcessTrusted(),
              let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier,
              !settings.excludedBundleIDs.contains(app.bundleIdentifier ?? "") else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.3)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused else { return nil }
        let element = unsafeDowncast(focused as AnyObject, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(element, 0.3)
        var node: AXUIElement? = element
        var match: (AXUIElement, String)?
        for _ in 0..<8 {
            guard let candidate = node else { break }
            if stringAttribute("AXSubrole", candidate) == "AXSecureTextField" { return nil }
            if let text = selectedText(candidate), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                match = (candidate, text)
                break
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(candidate, kAXParentAttribute as CFString, &parent) == .success,
                  let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            node = unsafeDowncast(parent as AnyObject, to: AXUIElement.self)
        }
        guard let (selectionElement, text) = match else { return nil }
        var selectedTextSettable = DarwinBoolean(false)
        var valueSettable = DarwinBoolean(false)
        _ = AXUIElementIsAttributeSettable(selectionElement, kAXSelectedTextAttribute as CFString, &selectedTextSettable)
        _ = AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &valueSettable)
        var editableValue: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, "AXEditable" as CFString, &editableValue)
        let isEditable = selectedTextSettable.boolValue || valueSettable.boolValue || (editableValue as? Bool == true)
        let context = TextActionContext(text: text, isLiveSelection: true, isEditable: isEditable,
                                        sourcePID: app.processIdentifier, bounds: selectionBounds(selectionElement))
        return TextSelectionSnapshot(context: context, element: selectionElement)
    }

    private func selectedText(_ element: AXUIElement) -> String? {
        var selected: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selected) == .success,
           let text = selected as? String, !text.isEmpty { return text }
        var markerRange: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXSelectedTextMarkerRange" as CFString, &markerRange) == .success,
              let markerRange else { return nil }
        selected = nil
        guard AXUIElementCopyParameterizedAttributeValue(
            element, "AXStringForTextMarkerRange" as CFString, markerRange, &selected
        ) == .success else { return nil }
        return selected as? String
    }

    private func focusedEditableContext(text: String) -> TextActionContext? {
        guard AXIsProcessTrusted(), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.3)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = unsafeDowncast(focused as AnyObject, to: AXUIElement.self)
        guard stringAttribute("AXSubrole", element) != "AXSecureTextField" else { return nil }
        var editableValue: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, "AXEditable" as CFString, &editableValue)
        var valueSettable = DarwinBoolean(false)
        _ = AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &valueSettable)
        return TextActionContext(text: text, isLiveSelection: false,
                                 isEditable: valueSettable.boolValue || (editableValue as? Bool == true),
                                 sourcePID: pid)
    }

    private func stringAttribute(_ name: String, _ element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private func selectionBounds(_ element: AXUIElement) -> CGRect? {
        var range: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success,
           let range, CFGetTypeID(range) == AXValueGetTypeID() {
            var characters = CFRange(location: 0, length: 0)
            if AXValueGetValue(range as! AXValue, .cfRange, &characters), characters.length > 0 {
                var lastCharacter = CFRange(location: characters.location + characters.length - 1, length: 1)
                if let bounds = rangeBounds(element, range: AXValueCreate(.cfRange, &lastCharacter)) {
                    return bounds
                }
            }
            if let bounds = rangeBounds(element, range: range) { return bounds }
        }
        // 浏览器和部分自绘编辑器只公开文字标记选区。
        var markerRange: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXSelectedTextMarkerRange" as CFString, &markerRange) == .success,
              let markerRange else { return nil }
        return rangeBounds(element, range: markerRange, attribute: "AXBoundsForTextMarkerRange")
    }

    private func rangeBounds(_ element: AXUIElement, range: CFTypeRef?, attribute: String = kAXBoundsForRangeParameterizedAttribute) -> CGRect? {
        guard let range else { return nil }
        var bounds: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, attribute as CFString, range, &bounds) == .success,
              let bounds, CFGetTypeID(bounds) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        return AXValueGetValue(bounds as! AXValue, .cgRect, &rect) && !rect.isEmpty ? rect : nil
    }

    private func copySelectionTemporarily() async -> String? {
        guard AXIsProcessTrusted(), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.3)
        var focused: CFTypeRef?
        if AXUIElementCopyAttributeValue(root, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
           let focused, CFGetTypeID(focused) == AXUIElementGetTypeID(),
           stringAttribute("AXSubrole", unsafeDowncast(focused as AnyObject, to: AXUIElement.self)) == "AXSecureTextField" {
            return nil
        }
        let board = NSPasteboard.general
        let snapshot = TextActionPasteboardSnapshot.capture(board)
        let originalCount = board.changeCount
        postCommandKey(8, pid: pid)
        var copied: String?
        for _ in 0..<15 {
            try? await Task.sleep(for: .milliseconds(30))
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { break }
            if board.changeCount != originalCount {
                copied = board.string(forType: .string)
                break
            }
        }
        if board.changeCount != originalCount {
            snapshot.restore(to: board)
        }
        return copied?.isEmpty == false ? copied : nil
    }

    private func postCommandKey(_ key: CGKeyCode, pid: pid_t) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            event.flags = .maskCommand
            event.postToPid(pid)
        }
    }

    private func sourceStillActive() -> Bool {
        guard let pid = context?.sourcePID else { return false }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    func perform(_ action: TextBuiltinAction) {
        guard let context else { return }
        error = nil
        needsAIConfiguration = false
        switch action {
        case .copy:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(context.text, forType: .string)
            TextActionPanelController.shared.hide()
        case .cut, .paste:
            guard context.isEditable, sourceStillActive(), let pid = context.sourcePID else {
                error = TextActionRuntimeError.replacementUnavailable.localizedDescription; return
            }
            postCommandKey(action == .cut ? 7 : 9, pid: pid)
            TextActionPanelController.shared.hide()
        case .search:
            guard let url = TextActionURL.render("https://www.google.com/search?q={query}", text: context.text) else { return }
            NSWorkspace.shared.open(url)
            TextActionPanelController.shared.hide()
        case .calendar:
            do {
                let configured = defaults.string(forKey: "textActions.calendarProvider") ?? "native"
                let provider = OpenClipCalendarProvider(rawValue: configured) ?? .native
                let url = try OpenClipCalendarAction(provider: provider).destination(for: context.text)
                guard NSWorkspace.shared.open(url) else {
                    if url.isFileURL { try? FileManager.default.removeItem(at: url) }
                    error = L("textAction.error.calendarOpen")
                    return
                }
                if url.isFileURL {
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(20))
                        try? FileManager.default.removeItem(at: url)
                    }
                }
                TextActionPanelController.shared.hide()
            } catch OpenClipCalendarError.noDate {
                error = L("textAction.error.calendarDate")
            } catch {
                self.error = L("textAction.error.calendarOpen")
            }
        case .translate, .summarize, .rewrite:
            isBusy = true
            Task { @MainActor in
                do { result = try await TextActionAIClient().run(context.text, action: action) }
                catch {
                    self.error = error.localizedDescription
                    if let translationError = error as? TranslationError {
                        switch translationError {
                        case .missingAPIKey, .invalidEndpoint, .missingModel: self.needsAIConfiguration = true
                        default: break
                        }
                    }
                }
                isBusy = false
            }
        default:
            result = TextActionCatalog.transform(context.text, using: action)
        }
    }

    func perform(_ action: TextCustomAction) {
        guard let context else { return }
        error = nil
        needsAIConfiguration = false
        if action.kind == .url {
            guard let url = TextActionURL.render(action.source, text: context.text) else {
                error = L("textAction.error.invalidURL"); return
            }
            NSWorkspace.shared.open(url)
            TextActionPanelController.shared.hide()
            return
        }
        isBusy = true
        Task { @MainActor in
            do { result = try await TextActionScriptRunner.run(action, input: context.text) }
            catch { self.error = error.localizedDescription }
            isBusy = false
        }
    }

    func copyResult() {
        guard let result else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result, forType: .string)
        TextActionPanelController.shared.hide()
    }

    func replaceResult() {
        guard let result, let context, context.isLiveSelection,
              context.isEditable, sourceStillActive(), let selectedElement, let pid = context.sourcePID else {
            error = TextActionRuntimeError.replacementUnavailable.localizedDescription; return
        }
        var current: CFTypeRef?
        guard AXUIElementCopyAttributeValue(selectedElement, kAXSelectedTextAttribute as CFString, &current) == .success,
              current as? String == context.text else {
            error = TextActionRuntimeError.selectionChanged.localizedDescription; return
        }
        if AXUIElementSetAttributeValue(selectedElement, kAXSelectedTextAttribute as CFString, result as CFString) == .success {
            TextActionPanelController.shared.hide()
            return
        }
        // 许多编辑器可以输入文字，但不允许设置 AXSelectedText；显式替换时短暂借用剪贴板。
        let board = NSPasteboard.general
        let snapshot = TextActionPasteboardSnapshot.capture(board)
        let temporary = NSPasteboardItem()
        temporary.setString(result, forType: .string)
        temporary.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        board.clearContents()
        board.writeObjects([temporary])
        let temporaryCount = board.changeCount
        postCommandKey(9, pid: pid)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            if board.changeCount == temporaryCount {
                snapshot.restore(to: board)
            }
        }
        TextActionPanelController.shared.hide()
    }
}
