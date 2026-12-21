import Foundation

/// Runs a command line tool and talks to it line by line. Blocking: call it off the main thread.
enum CommandRunner {
    struct Output {
        var data: Data
        var stderr: String
        var exitCode: Int32?
    }

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var buffer = Data()
        var all = Data()
        var errors = Data()
        var match: Data?
    }

    /// Sends `input`, then waits for the tool to exit, or, if `onLine` is given, until it returns true for a line.
    /// `onLine` can write further lines with the function it is passed.
    static func run(
        _ executable: URL, _ arguments: [String], environment: [String: String],
        input: [String] = [], timeout: TimeInterval = 40,
        onLine: ((Data, (String) -> Void) -> Bool)? = nil
    ) throws -> Output {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        // The tool's own directory goes first: a CLI installed through npm finds its matching `node` there.
        var environment = environment
        environment["PATH"] = executable.deletingLastPathComponent().path + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
        process.environment = environment
        process.currentDirectoryURL = try workingDirectory()

        let (stdin, stdout, stderr) = (Pipe(), Pipe(), Pipe())
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        let state = State()
        let done = DispatchSemaphore(value: 0)
        let send: (String) -> Void = { line in
            try? stdin.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
        }

        stdout.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                done.signal()
                return
            }
            state.lock.lock()
            defer { state.lock.unlock() }
            state.all.append(chunk)
            guard let onLine, state.match == nil else { return }
            state.buffer.append(chunk)
            while let newline = state.buffer.firstIndex(of: 0x0A) {
                let line = Data(state.buffer[..<newline])
                state.buffer = Data(state.buffer[state.buffer.index(after: newline)...])
                if onLine(line, send) {
                    state.match = line
                    done.signal()
                    return
                }
            }
        }
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil; return }
            state.lock.lock()
            state.errors.append(chunk)
            state.lock.unlock()
        }

        try process.run()
        input.forEach(send)
        if onLine == nil { try? stdin.fileHandleForWriting.close() }

        let finished = done.wait(timeout: .now() + timeout) == .success
        stdout.fileHandleForReading.readabilityHandler = nil
        stderr.fileHandleForReading.readabilityHandler = nil
        try? stdin.fileHandleForWriting.close()
        stop(process)

        state.lock.lock()
        defer { state.lock.unlock() }
        guard finished else { throw UsageError.timedOut }
        return Output(
            data: onLine == nil ? state.all : (state.match ?? Data()),
            stderr: String(decoding: state.errors.suffix(400), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
            exitCode: process.isRunning ? nil : process.terminationStatus
        )
    }

    private static func stop(_ process: Process) {
        func waitForExit(_ seconds: TimeInterval) {
            let deadline = Date().addingTimeInterval(seconds)
            while process.isRunning && Date() < deadline { usleep(20_000) }
        }
        waitForExit(1)
        if process.isRunning { process.terminate(); waitForExit(2) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }

    /// An empty folder of our own, so no tool picks up project settings or asks for access to the user's files.
    private static func workingDirectory() throws -> URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AIUsageMonitor/empty", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
