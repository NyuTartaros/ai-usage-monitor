import Foundation

/// Runs a CLI in a hidden terminal, for tools that show an account's usage only on an interactive screen.
/// Blocking: call it off the main thread.
final class TerminalSession {
    private let process = Process()
    private let master: Int32
    private var bytes = Data()
    private var lastOutput = Date()

    init(_ executable: URL, _ arguments: [String], environment: [String: String], directory: URL) throws {
        var size = winsize(ws_row: 50, ws_col: 120, ws_xpixel: 0, ws_ypixel: 0)
        var (master, slave): (Int32, Int32) = (-1, -1)
        guard openpty(&master, &slave, nil, nil, &size) == 0 else { throw UsageError.service("Could not open a terminal") }
        self.master = master
        _ = fcntl(master, F_SETFD, FD_CLOEXEC)
        _ = fcntl(master, F_SETFL, O_NONBLOCK)
        let terminal = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment.merging(["TERM": "xterm-256color"]) { $1 }
        process.currentDirectoryURL = directory
        process.standardInput = terminal
        process.standardOutput = terminal
        process.standardError = terminal
        do { try process.run() } catch { Darwin.close(master); throw error }
        try? terminal.close()
    }

    /// Everything shown so far, without colors and cursor movement.
    var text: String { TerminalText.plain(String(decoding: bytes, as: UTF8.self)) }

    func clear() { bytes.removeAll() }

    func type(_ text: String) { _ = Array(text.utf8).withUnsafeBytes { write(master, $0.baseAddress, $0.count) } }

    /// Reads until `done` accepts the text and the tool has been quiet for `quiet` seconds. False when time runs out.
    func wait(_ seconds: TimeInterval, quiet: TimeInterval = 0.4, until done: (String) -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            var chunk = [UInt8](repeating: 0, count: 65536)
            let count = read(master, &chunk, chunk.count)
            if count > 0 {
                bytes.append(contentsOf: chunk[..<count])
                lastOutput = Date()
                continue
            }
            if Date().timeIntervalSince(lastOutput) >= quiet, done(text) { return true }
            if !process.isRunning { return done(text) }
            usleep(50_000)
        }
        return false
    }

    func close() {
        if process.isRunning { process.terminate() }
        let deadline = Date().addingTimeInterval(2)
        while process.isRunning && Date() < deadline { usleep(20_000) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        Darwin.close(master)
    }
}

enum TerminalText {
    static func plain(_ raw: String) -> String {
        // A jump to the right stands for spaces. Everything else that is not text is dropped.
        var text = raw
        while let jump = text.range(of: "\u{1B}\\[[0-9]*C", options: .regularExpression) {
            let count = Int(text[jump].dropFirst(2).dropLast()) ?? 1
            text.replaceSubrange(jump, with: String(repeating: " ", count: min(count, 500)))
        }
        let codes = "\u{1B}\\[[0-9;?<>=]*[ -/]*[@-~]|\u{1B}\\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\\\)|\u{1B}[=>78]|\u{1B}[()][0-9A-B]|\r"
        return text.replacingOccurrences(of: codes, with: "", options: .regularExpression)
    }
}
