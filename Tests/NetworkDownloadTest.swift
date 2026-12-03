import Foundation
@main struct DownloadTest {
 static func main() async throws {
  let root = URL(fileURLWithPath: CommandLine.arguments[1]); let dir = URL(fileURLWithPath: CommandLine.arguments[2]); let input = CommandLine.arguments[3]
  let runner = ProcessRunner(); runner.reset(); let engine = MediaEngine(tools: Tools(root: root), runner: runner)
  let url = try await engine.download(input, directory: dir)
  let info = try await engine.probe(url, directory: dir)
  guard info.duration > 0 && info.hasAudio else { fatalError("Downloaded source invalid") }
  print("PASS download: \(info.width)x\(info.height), \(info.duration)s, \(url.lastPathComponent)")
 }
}
