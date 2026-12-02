import Darwin
import Foundation

@MainActor
struct TextActionAIClient {
    private struct Message: Encodable { let role: String; let content: String }
    private struct Payload: Encodable { let model: String; let messages: [Message]; let temperature: Double }

    func run(_ text: String, action: TextBuiltinAction) async throws -> String {
        let defaults = UserDefaults.standard
        let configuration = try TranslationAIConfiguration(
            endpoint: TranslationSettingsValue.resolved(defaults.string(forKey: TranslationSettingsKey.endpoint), fallback: TranslationSettingsKey.defaultEndpoint),
            model: TranslationSettingsValue.resolved(defaults.string(forKey: TranslationSettingsKey.model), fallback: TranslationSettingsKey.defaultModel),
            apiKey: TranslationAPIKeyStore.load()
        )
        let target = TranslationLanguage(rawValue: defaults.string(forKey: TranslationSettingsKey.targetLanguage) ?? "") ?? .simplifiedChinese
        let request = try Self.makeRequest(text, action: action, configuration: configuration, targetLanguage: target)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw TranslationError.invalidResponse }
        guard (200...299).contains(response.statusCode) else { throw TranslationError.requestFailed("HTTP \(response.statusCode)") }
        return try OpenAICompatibleTranslationResponse.translation(from: data)
    }

    static func makeRequest(
        _ text: String,
        action: TextBuiltinAction,
        configuration: TranslationAIConfiguration,
        targetLanguage: TranslationLanguage
    ) throws -> URLRequest {
        let instruction: String
        switch action {
        case .translate:
            instruction = L("textAction.ai.translatePrompt", targetLanguage.displayName)
        case .summarize: instruction = L("textAction.ai.summarizePrompt")
        case .rewrite: instruction = L("textAction.ai.rewritePrompt")
        default: throw TextActionRuntimeError.emptyResult
        }
        var request = URLRequest(url: configuration.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(configuration.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(Payload(model: configuration.model, messages: [
            Message(role: "system", content: instruction), Message(role: "user", content: text)
        ], temperature: 0.2))
        return request
    }
}

enum TextActionScriptRunner {
    static func run(_ action: TextCustomAction, input: String, timeout: TimeInterval = 15) async throws -> String {
        try await Task.detached(priority: .userInitiated) { try runSynchronously(action, input: input, timeout: timeout) }.value
    }

    private static func runSynchronously(_ action: TextCustomAction, input: String, timeout: TimeInterval) throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MenuTools-TextAction-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inputURL = directory.appendingPathComponent("input.txt")
        let outputURL = directory.appendingPathComponent("stdout.txt")
        let errorURL = directory.appendingPathComponent("stderr.txt")
        try Data(input.utf8).write(to: inputURL)
        FileManager.default.createFile(atPath: outputURL.path, contents: nil)
        FileManager.default.createFile(atPath: errorURL.path, contents: nil)
        let process = Process()
        switch action.kind {
        case .shell:
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-c", action.source]
            process.standardInput = try FileHandle(forReadingFrom: inputURL)
        case .appleScript, .javaScript:
            let scriptURL = directory.appendingPathComponent(action.kind == .appleScript ? "action.applescript" : "action.js")
            try Data(action.source.utf8).write(to: scriptURL)
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = (action.kind == .javaScript ? ["-l", "JavaScript"] : []) + [scriptURL.path, input]
        case .url: throw TextActionValidationError.invalidURL
        }
        process.standardOutput = try FileHandle(forWritingTo: outputURL)
        process.standardError = try FileHandle(forWritingTo: errorURL)
        try process.run()
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.03)
        }
        if process.isRunning {
            process.terminate()
            let killDeadline = Date().addingTimeInterval(0.3)
            while process.isRunning && Date() < killDeadline { Thread.sleep(forTimeInterval: 0.01) }
            if process.isRunning { _ = Darwin.kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
            throw TextActionRuntimeError.timedOut
        }
        let outputHandle = try FileHandle(forReadingFrom: outputURL)
        defer { try? outputHandle.close() }
        let errorHandle = try FileHandle(forReadingFrom: errorURL)
        defer { try? errorHandle.close() }
        let output = String(data: try outputHandle.read(upToCount: 1_000_000) ?? Data(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let stderr = String(data: try errorHandle.read(upToCount: 20_000) ?? Data(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard process.terminationStatus == 0 else { throw TextActionRuntimeError.scriptFailed(stderr.isEmpty ? "Exit \(process.terminationStatus)" : stderr) }
        guard !output.isEmpty else { throw TextActionRuntimeError.emptyResult }
        return output
    }
}
