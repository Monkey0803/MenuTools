import Foundation

enum TextBuiltinAction: String, CaseIterable, Codable, Hashable, Sendable {
    case copy, cut, paste, search, uppercase, lowercase, titleCase, camelCase, calculate, calendar, translate, summarize, rewrite

    var titleKey: String { "textAction.action.\(rawValue)" }
    var symbol: String {
        switch self {
        case .copy: "doc.on.doc"
        case .cut: "scissors"
        case .paste: "doc.on.clipboard"
        case .search: "magnifyingglass"
        case .uppercase, .lowercase, .titleCase, .camelCase: "textformat"
        case .calculate: "plus.forwardslash.minus"
        case .calendar: "calendar.badge.plus"
        case .translate: "character.bubble"
        case .summarize: "text.alignleft"
        case .rewrite: "pencil.line"
        }
    }
}

struct TextActionContext: Equatable, Sendable {
    let text: String
    let isLiveSelection: Bool
    let isEditable: Bool
    var sourcePID: pid_t? = nil
    var bounds: CGRect? = nil
}

enum TextActionCatalog {
    static func available(in context: TextActionContext) -> [TextBuiltinAction] {
        let hasText = !context.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return TextBuiltinAction.allCases.filter { action in
            switch action {
            case .copy, .cut: return hasText && context.isLiveSelection && (action != .cut || context.isEditable)
            case .paste: return context.isEditable
            case .calculate: return hasText && transform(context.text, using: .calculate) != nil
            case .calendar: return hasText && OpenClipCalendarAction(provider: .native).isEnabled(for: context.text)
            default: return hasText
            }
        }
    }

    static func transform(_ text: String, using action: TextBuiltinAction) -> String? {
        switch action {
        case .uppercase: return text.uppercased()
        case .lowercase: return text.lowercased()
        case .titleCase: return text.capitalized
        case .camelCase:
            let words = text.split { !$0.isLetter && !$0.isNumber }
            guard let first = words.first else { return "" }
            return first.lowercased() + words.dropFirst().map { $0.capitalized }.joined()
        case .calculate: return TextArithmetic.evaluate(text)
        default: return nil
        }
    }
}

enum TextActionURL {
    static func render(_ template: String, text: String) -> URL? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: template.replacingOccurrences(of: "{query}", with: encoded)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil else { return nil }
        return url
    }
}

private struct TextArithmetic {
    private let tokens: [Character]
    private var index = 0

    private init(_ expression: String) { tokens = Array(expression.filter { !$0.isWhitespace }) }

    static func evaluate(_ expression: String) -> String? {
        var parser = Self(expression)
        guard !parser.tokens.isEmpty, let value = parser.parseExpression(),
              parser.index == parser.tokens.count, value.isFinite else { return nil }
        return value.rounded() == value ? String(format: "%.0f", value) : String(value)
    }

    private mutating func parseExpression() -> Double? {
        guard var value = parseTerm() else { return nil }
        while let op = current, op == "+" || op == "-" {
            index += 1
            guard let rhs = parseTerm() else { return nil }
            value = op == "+" ? value + rhs : value - rhs
        }
        return value
    }

    private mutating func parseTerm() -> Double? {
        guard var value = parseFactor() else { return nil }
        while let op = current, op == "*" || op == "/" {
            index += 1
            guard let rhs = parseFactor() else { return nil }
            if op == "/" && rhs == 0 { return nil }
            value = op == "*" ? value * rhs : value / rhs
        }
        return value
    }

    private mutating func parseFactor() -> Double? {
        guard let current else { return nil }
        if current == "-" { index += 1; return parseFactor().map { -$0 } }
        if current == "(" {
            index += 1
            guard let value = parseExpression(), self.current == ")" else { return nil }
            index += 1
            return value
        }
        let start = index
        while let character = self.current, character.isNumber || character == "." { index += 1 }
        guard index > start else { return nil }
        return Double(String(tokens[start..<index]))
    }

    private var current: Character? { index < tokens.count ? tokens[index] : nil }
}

enum TextCustomActionKind: String, CaseIterable, Codable, Sendable {
    case url, shell, appleScript, javaScript
    var titleKey: String { "textAction.kind.\(rawValue)" }
}

enum TextActionValidationError: LocalizedError, Equatable {
    case emptyTitle, emptySource, invalidURL, duplicateID

    var errorDescription: String? {
        switch self {
        case .emptyTitle: L("textAction.error.emptyTitle")
        case .emptySource: L("textAction.error.emptySource")
        case .invalidURL: L("textAction.error.invalidURL")
        case .duplicateID: L("textAction.error.duplicateID")
        }
    }
}

struct TextCustomAction: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var title: String
    var kind: TextCustomActionKind
    var source: String
    var isEnabled = true

    func validated() throws -> Self {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw TextActionValidationError.emptyTitle }
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw TextActionValidationError.emptySource }
        if kind == .url {
            guard let components = URLComponents(string: source),
                  ["https", "http"].contains(components.scheme?.lowercased() ?? ""),
                  components.host != nil else { throw TextActionValidationError.invalidURL }
        }
        return self
    }
}

struct TextActionSettings: Codable, Equatable, Sendable {
    var autoShow = true
    var disabledBuiltins: Set<TextBuiltinAction> = []
    var builtinOrder: [TextBuiltinAction] = TextBuiltinAction.allCases
    var customActions: [TextCustomAction] = []
    var excludedBundleIDs: Set<String> = []

    func visibleBuiltins(query: String, context: TextActionContext) -> [TextBuiltinAction] {
        let available = Set(TextActionCatalog.available(in: context))
        let ordered = builtinOrder + TextBuiltinAction.allCases.filter { !builtinOrder.contains($0) }
        return ordered.filter {
            available.contains($0) && !disabledBuiltins.contains($0) &&
            (query.isEmpty || $0.rawValue.localizedStandardContains(query) || L($0.titleKey).localizedStandardContains(query))
        }
    }

    func validated() throws -> Self {
        var ids: Set<UUID> = []
        for action in customActions {
            _ = try action.validated()
            guard ids.insert(action.id).inserted else { throw TextActionValidationError.duplicateID }
        }
        return self
    }
}
