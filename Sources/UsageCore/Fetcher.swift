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
        case .cursor:
            // After Cursor's switch to the Grok CLI, `cursor-agent` can start Grok. Only the real one has the usage screen.
            candidates = tools.candidates("cursor-agent").filter { $0.resolvingSymlinksInPath().path.contains("/cursor-agent/versions/") }
            missing = "Cursor CLI (cursor-agent) not found. Install it and sign in."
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
                case .cursor: return try cursor(executable, tools.environment)
                }
            } catch { firstError = firstError ?? error }
        }
        throw firstError!
    }

    private static func field(_ line: Data, _ key: String) -> Any? {
        (try? JSONSerialization.jsonObject(with: line) as? [String: Any])?[key]
    }

    private static func codex(_ executable: URL, _ environment: [String: String]) throws -> ProviderUsage {
        let hello = #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"ai_usage_monitor","title":"AI Usage Monitor","version":"1.3.3"}}}"#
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

    /// Claude Code keeps the account profile, and with it the plan, for up to a day. With a new, empty settings folder it
    /// has none and asks for the current one, so a plan change shows at the next check. The sign-in stays where it is:
    /// only the CLI reads it.
    private static func claude(_ executable: URL, _ environment: [String: String]) throws -> ProviderUsage {
        let ownFolder = environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : $0 }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AIUsageMonitor-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        if (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil {
            var isolated = environment
            isolated["CLAUDE_CONFIG_DIR"] = folder.path
            isolated["CLAUDE_SECURESTORAGE_CONFIG_DIR"] = environment["CLAUDE_SECURESTORAGE_CONFIG_DIR"] ?? ownFolder ?? ""
            if let reply = try? claudeUsage(executable, isolated),
               let profile = try? Data(contentsOf: folder.appendingPathComponent(".claude.json")),
               let usage = try? ClaudeParser.parse(reply, profile: profile), usage.plan != nil {
                return usage
            }
        }

        // Otherwise use the saved plan, which can be out of date. Without it the limits still show.
        let reply = try claudeUsage(executable, environment)
        let account = try? CommandRunner.run(executable, ["auth", "status", "--json"], environment: environment, timeout: 10)
        let saved = URL(fileURLWithPath: ownFolder ?? NSHomeDirectory()).appendingPathComponent(".claude.json")
        return try ClaudeParser.parse(reply, account: account?.data ?? Data(), profile: try? Data(contentsOf: saved))
    }

    private static func claudeUsage(_ executable: URL, _ environment: [String: String]) throws -> Data {
        let request = #"{"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}}"#
        let arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                         "--no-session-persistence", "--strict-mcp-config", "--setting-sources", ""]
        return try nonEmpty(CommandRunner.run(executable, arguments, environment: environment, input: [request]) { line, _ in
            field(line, "type") as? String == "control_response"
        })
    }

    private static func antigravity(_ executable: URL, _ environment: [String: String]) throws -> ProviderUsage {
        let usage = try AntigravityParser.parse(nonEmpty(CommandRunner.run(executable, ["usage", "--json"], environment: environment)))
        return usage.with(plan: antigravityPlan(executable, environment))
    }

    private static let planLock = NSLock()
    nonisolated(unsafe) private static var savedPlan: (plan: Plan, readAt: Date)?

    /// Antigravity names the plan only when a session opens, so one is opened and closed without a prompt. It runs in a
    /// temporary data folder, which keeps it out of the user's history, settings and MCP servers. Read every 6 hours.
    private static func antigravityPlan(_ executable: URL, _ environment: [String: String]) -> Plan? {
        planLock.lock()
        defer { planLock.unlock() }
        if let saved = savedPlan, Date().timeIntervalSince(saved.readAt) < 6 * 3600 { return saved.plan }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AIUsageMonitor-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return savedPlan?.plan }
        defer { try? FileManager.default.removeItem(at: folder) }

        let hello = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":1,"clientCapabilities":{}}}"#
        let parameters: [String: Any] = ["cwd": folder.path, "mcpServers": [String]()]
        let open: [String: Any] = ["jsonrpc": "2.0", "id": 2, "method": "session/new", "params": parameters]
        guard let request = try? JSONSerialization.data(withJSONObject: open) else { return savedPlan?.plan }
        let output = try? CommandRunner.run(
            executable, ["acp", "--gemini-dir", folder.path, "--include-default-customizations=false"],
            environment: environment, input: [hello], timeout: 15
        ) { line, send in
            switch field(line, "id") as? Int {
            case 1: send(String(decoding: request, as: UTF8.self)); return false
            case 2: return true
            default: return false
            }
        }
        if let plan = output.flatMap({ AntigravityParser.plan($0.data) }) { savedPlan = (plan, Date()) }
        return savedPlan?.plan
    }

    /// Cursor shows usage only on its `/usage` screen, so that screen is opened in a hidden terminal and read.
    private static func cursor(_ executable: URL, _ environment: [String: String]) throws -> ProviderUsage {
        // A temporary settings folder keeps the user's own settings and chats out of it. The "static" channel stops the
        // CLI from updating itself or switching to the Grok CLI, which it otherwise does whenever its screen opens.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AIUsageMonitor-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = #"{"version":1,"permissions":{"allow":[],"deny":[]},"editor":{"vimMode":false},"channel":"static"}"#
        try Data(settings.utf8).write(to: folder.appendingPathComponent("cli-config.json"))
        try Data(#"{"schema":1,"optedOutAt":"2026-01-01T00:00:00.000Z"}"#.utf8).write(to: folder.appendingPathComponent("grok-switch-opt-out.json"))
        var environment = environment
        environment["CURSOR_CONFIG_DIR"] = folder.path

        let status = try CommandRunner.run(executable, ["status"], environment: environment, timeout: 20)
        if String(decoding: status.data, as: UTF8.self).contains("Not logged in") {
            throw UsageError.service("Not signed in. Run `cursor-agent login` in Terminal.")
        }

        // Ask mode is read-only, and the only folder it is given is this app's own empty one.
        let session = try TerminalSession(executable, ["--trust", "--mode", "ask"], environment: environment, directory: CommandRunner.workingDirectory())
        defer { session.close() }
        guard session.wait(20, quiet: 0.8, until: { $0.contains("→ ") }) else { throw UsageError.timedOut }
        session.clear()
        session.type("/usage")
        // Return is pressed only once the CLI offers its own usage command. Otherwise the text would go to a model.
        guard session.wait(6, until: { $0.contains("→ /usage  ") && $0.contains("Show plan and on-demand usage") }) else {
            throw UsageError.unexpectedResponse("this Cursor CLI has no /usage command")
        }
        session.clear()
        session.type("\r")
        let failures = ["Failed to load usage data", "Not logged in", "not available"]
        guard session.wait(15, until: { text in text.contains("Esc to close") || failures.contains { text.contains($0) } }) else { throw UsageError.timedOut }
        if !session.text.contains("Esc to close") { throw UsageError.service("Cursor could not load usage data. Will retry automatically.") }
        return try CursorParser.parse(session.text)
    }

    private static func nonEmpty(_ output: CommandRunner.Output) throws -> Data {
        if output.data.isEmpty {
            throw UsageError.service(output.stderr.isEmpty ? "No reply. Check that the CLI is signed in and up to date." : String(output.stderr.suffix(200)))
        }
        return output.data
    }
}
