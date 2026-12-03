import Foundation

/// Helpers are invoked directly with argument arrays; source URLs and paths never enter a shell.
final class ProcessRunner: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false
    func reset() { lock.lock(); cancelled = false; lock.unlock() }
    func cancel() {
        lock.lock(); cancelled = true; let p = process; lock.unlock()
        if let p, p.isRunning { p.terminate() }
    }
    private func prepare(_ p: Process) throws {
        lock.lock(); defer { lock.unlock() }
        if cancelled { throw CancellationError() }
        process = p
        try p.run()
    }
    func run(_ executable: URL, _ arguments: [String], in directory: URL, logName: String = "process.log") async throws -> String {
        try await Task.detached(priority: .userInitiated) { [self] in
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let log = directory.appendingPathComponent(logName)
            FileManager.default.createFile(atPath: log.path, contents: nil)
            let output = try FileHandle(forWritingTo: log)
            defer { try? output.close() }
            let p = Process()
            p.executableURL = executable
            p.arguments = arguments
            p.currentDirectoryURL = directory
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = executable.deletingLastPathComponent().path + ":/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
            p.environment = env
            p.standardOutput = output
            p.standardError = output
            try prepare(p)
            p.waitUntilExit()
            let stopped = lock.withLock { let value = cancelled; process = nil; return value }
            if stopped { throw CancellationError() }
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            guard p.terminationStatus == 0 else {
                throw AppFailure(message: "\(executable.lastPathComponent): \(text.suffix(2000))")
            }
            return text
        }.value
    }
}

struct Tools {
    let root: URL
    init(root: URL? = nil) { self.root = root ?? Bundle.main.resourceURL! }
    func tool(_ name: String) -> URL { root.appendingPathComponent("tools/" + name) }
    var model: URL { root.appendingPathComponent("models/ggml-base.bin") }
    func verify() throws {
        for name in ["ffmpeg", "ffprobe", "whisper-cli", "yt-dlp", "deno"] {
            guard FileManager.default.isExecutableFile(atPath: tool(name).path) else { throw AppFailure(message: "Не найден компонент \(name). Используйте полную сборку ClipNest.app.") }
        }
        guard FileManager.default.fileExists(atPath: model.path) else { throw AppFailure(message: "Не найдена модель распознавания речи.") }
    }
}
