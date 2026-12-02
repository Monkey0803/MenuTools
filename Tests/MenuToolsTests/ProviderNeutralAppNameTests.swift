import Testing
@testable import MenuTools

@Test("AI 应用的显示名不暴露供应商，普通应用保持原名")
func providerNeutralAppDisplayName() {
    #expect(ProviderNeutralAppName.displayName("ChatGPT", bundleIdentifier: "com.openai.codex") == L("common.aiApplication"))
    #expect(ProviderNeutralAppName.displayName("Claude", bundleIdentifier: "com.anthropic.claude") == L("common.aiApplication"))
    #expect(ProviderNeutralAppName.displayName("DeepSeek", bundleIdentifier: nil) == L("common.aiApplication"))
    #expect(ProviderNeutralAppName.displayName("Google Chrome", bundleIdentifier: "com.google.Chrome") == "Google Chrome")
    #expect(ProviderNeutralAppName.displayName("Microsoft Word", bundleIdentifier: "com.microsoft.Word") == "Microsoft Word")
    #expect(ProviderNeutralAppName.redactedText("ChatGPT: 设备错误") == "\(L("common.aiApplication")): 设备错误")
}

@Test("菜单栏最响应用标题不显示 AI 供应商名称")
func appVolumeMenuBarHidesAIProviderName() {
    let title = AppVolumeMenuBarPresenter.title(
        mode: .loudest,
        masterVolume: 0.5,
        isMuted: false,
        loudest: (name: "ChatGPT", volume: 0.7)
    )
    #expect(title?.contains("ChatGPT") == false)
}
