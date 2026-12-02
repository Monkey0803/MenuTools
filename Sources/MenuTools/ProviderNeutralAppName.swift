import Foundation

/// 仅处理展示文字；调用、查找、持久化仍使用应用的真实名称和标识。
enum ProviderNeutralAppName {
    private static let providerNames = [
        "chatgpt", "openai", "claude", "anthropic", "gemini", "deepseek",
        "copilot", "perplexity", "grok", "openrouter", "qwen", "kimi",
        "chatglm", "\u{901A}\u{4E49}\u{5343}\u{95EE}", "\u{8C46}\u{5305}",
        "\u{667A}\u{8C31}\u{6E05}\u{8A00}", "\u{6587}\u{5FC3}\u{4E00}\u{8A00}"
    ]

    static func displayName(_ name: String, bundleIdentifier: String? = nil) -> String {
        let identity = "\(name) \(bundleIdentifier ?? "")".lowercased()
        guard providerNames.contains(where: identity.contains) else { return name }
        return L("common.aiApplication")
    }

    static func redactedText(_ text: String) -> String {
        providerNames.reduce(text) { result, name in
            result.replacingOccurrences(
                of: name,
                with: L("common.aiApplication"),
                options: .caseInsensitive
            )
        }
    }
}
