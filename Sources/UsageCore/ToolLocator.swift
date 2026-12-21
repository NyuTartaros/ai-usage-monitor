import Foundation

/// Finds the CLIs. Apps opened from Finder do not get the PATH set in the user's shell, so it is read once from there.
struct ToolLocator {
    let environment: [String: String]

    static let shared = ToolLocator()

    private init() {
        let own = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        // Only what the CLIs need. API keys are left out on purpose: they would switch a CLI away from the subscription.
        let kept = ["USER", "LOGNAME", "TMPDIR", "SHELL", "CODEX_HOME", "CLAUDE_CONFIG_DIR",
                    "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY",
                    "http_proxy", "https_proxy", "all_proxy", "no_proxy"]
        let shell = Self.loginShellEnvironment(own["SHELL"] ?? "/bin/zsh")
        var result = ["HOME": home, "LANG": "en_US.UTF-8", "TERM": "dumb"]
        for key in kept { result[key] = shell[key] ?? own[key] }
        let common = ["\(home)/.local/bin", "\(home)/homebrew/bin", "/opt/homebrew/bin", "/usr/local/bin",
                      "\(home)/.npm-global/bin", "\(home)/.bun/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var seen = Set<String>()
        result["PATH"] = ((shell["PATH"] ?? "").split(separator: ":").map(String.init) + common)
            .filter { $0.hasPrefix("/") && seen.insert($0).inserted }.joined(separator: ":")
        environment = result
    }

    func candidates(_ name: String, alsoAt extra: [String] = []) -> [URL] {
        let onPath = (environment["PATH"] ?? "").split(separator: ":").map { "\($0)/\(name)" }
        var seen = Set<String>()
        return (onPath + extra)
            .filter { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
            .filter { seen.insert($0.resolvingSymlinksInPath().path).inserted }
    }

    private static func loginShellEnvironment(_ shell: String) -> [String: String] {
        let marker = "__AI_USAGE_ENV__"
        let base = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "LOGNAME": NSUserName(),
                    "SHELL": shell, "TERM": "dumb", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        guard let output = try? CommandRunner.run(
            URL(fileURLWithPath: shell), ["-ilc", "echo \(marker); /usr/bin/env"], environment: base, timeout: 8
        ) else { return [:] }
        let text = String(decoding: output.data, as: UTF8.self)
        guard let start = text.range(of: marker + "\n") else { return [:] }
        var result: [String: String] = [:]
        for line in text[start.upperBound...].split(separator: "\n") {
            guard let equals = line.firstIndex(of: "=") else { continue }
            result[String(line[..<equals])] = String(line[line.index(after: equals)...])
        }
        return result
    }
}
