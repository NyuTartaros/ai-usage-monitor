import Foundation

/// Asks each official CLI for its usage, with the same account query as `/usage` or `/status`. No prompt is sent to a
/// model, so checking uses no quota. The CLIs use their own sign-ins; this app never reads or stores a token.
public enum UsageFetcher {
    public static func fetch(_ provider: ProviderID) async throws -> ProviderUsage {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result { try fetchBlocking(provider) })
            }
        }
    }

    private static func fetchBlocking(_ provider: ProviderID) throws -> ProviderUsage {
        let tools = ToolLocator.shared
        let candidates: [URL]
        let missing: String
        switch provider {
        case .codex:
            let resources = ["/Applications", NSHomeDirectory() + "/Applications"].flatMap { root in
                ["\(root)/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
                 "\(root)/ChatGPT.app/Contents/Resources/codex",
                 "\(root)/Codex.app/Contents/Resources/codex"]
            }
            candidates = tools.candidates("codex", alsoAt: resources)
            missing = "Codex not found. Install the ChatGPT app or Codex CLI and sign in."
        case .claude:
            candidates = tools.candidates("claude", alsoAt: [NSHomeDirectory() + "/.claude/local/claude"])
            missing = "Claude Code not found. Install it and sign in."
        case .gemini:
            candidates = tools.candidates("agy")
            missing = "Antigravity CLI (agy) not found. Install it and sign in."
        }
        guard !candidates.isEmpty else { throw UsageError.notInstalled(missing) }

        // A machine can hold several copies, some outdated. Use the first one that answers.
        var firstError: Error?
        for executable in candidates {
            do {
                switch provider {
                case .codex: return try codex(executable, tools.environment)
                case .claude: return try claude(executable, tools.environment)
                case .gemini: return try antigravity(executable, tools.environment)
                }
            } catch { firstError = firstError ?? error }
        }
        throw firstError!
    }

    private static func field(_ line: Data, _ key: String) -> Any? {
        (try? JSONSerialization.jsonObject(with: line) as? [String: Any])?[key]
    }

    private static func codex(_ executable: URL, _ environment: [String: String]) throws -> ProviderUsage {
        let hello = #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"ai_usage_monitor","title":"AI Usage Monitor","version":"1.0.0"}}}"#
        let output = try CommandRunner.run(executable, ["app-server"], environment: environment, input: [hello]) { line, send in
            switch field(line, "id") as? Int {
            case 1:
                send(#"{"method":"initialized"}"#)
                send(#"{"id":2,"method":"account/rateLimits/read"}"#)
                return false
            case 2: return true
            default: return false
            }
        }
        return try CodexParser.parse(nonEmpty(output))
    }

    private static func claude(_ executable: URL, _ environment: [String: String]) throws -> ProviderUsage {
        let request = #"{"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}}"#
        let arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                         "--no-session-persistence", "--strict-mcp-config", "--setting-sources", ""]
        let output = try CommandRunner.run(executable, arguments, environment: environment, input: [request]) { line, _ in
            field(line, "type") as? String == "control_response"
        }
        return try ClaudeParser.parse(nonEmpty(output))
    }

    private static func antigravity(_ executable: URL, _ environment: [String: String]) throws -> ProviderUsage {
        try AntigravityParser.parse(nonEmpty(CommandRunner.run(executable, ["usage", "--json"], environment: environment)))
    }

    private static func nonEmpty(_ output: CommandRunner.Output) throws -> Data {
        if output.data.isEmpty {
            throw UsageError.service(output.stderr.isEmpty ? "No reply. Check that the CLI is signed in and up to date." : String(output.stderr.suffix(200)))
        }
        return output.data
    }
}
