import Foundation

@main struct TranscriptRecoveryTests {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 5 else { fatalError("Usage: TranscriptRecoveryTests resources projectFile outputProject workDirectory") }
        let tools = Tools(root: URL(fileURLWithPath: args[1]))
        let projectFile = URL(fileURLWithPath: args[2])
        let output = URL(fileURLWithPath: args[3])
        let dir = URL(fileURLWithPath: args[4])
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // This is the real failure: a valid Cyrillic segment accompanied by a raw BPE byte token.
        var invalidToken = Data(#"{"transcription":[{"text":"Привет мир","offsets":{"from":0,"to":1200},"tokens":[{"text":""#.utf8)
        invalidToken.append(0xD0)
        invalidToken.append(Data(#""}]}]}"#.utf8))
        assert(String(data: invalidToken, encoding: .utf8) == nil)
        let repaired = try MediaEngine.parseTranscript(invalidToken)
        assert(repaired.count == 1 && repaired[0].text == "Привет мир" && repaired[0].end == 1.2)
        let valid = Data(#"{"transcription":[{"text":"Привет мир","offsets":{"from":0,"to":1200}}]}"#.utf8)
        let ordinary = try MediaEngine.parseTranscript(valid)
        assert(ordinary[0].text == repaired[0].text && ordinary[0].start == repaired[0].start && ordinary[0].end == repaired[0].end)
        do { _ = try MediaEngine.parseTranscript(Data("{broken".utf8)); fatalError("Malformed JSON was accepted") }
        catch let failure as AppFailure { assert(failure.message.contains("расшифровку")) }
        print("PASS invalid UTF-8 token repair, preserved segment text/timestamps, ordinary JSON, explicit malformed-transcript error")
        var project = try JSONDecoder().decode(Project.self, from: Data(contentsOf: projectFile))
        let folder = projectFile.deletingLastPathComponent()
        let raw = try Data(contentsOf: folder.appendingPathComponent("transcript.json"))
        assert(String(data: raw, encoding: .utf8) == nil)
        project.captions = try MediaEngine.parseTranscript(raw)
        assert(project.captions.count > 100 && project.captions.allSatisfy { !$0.text.contains("�") })
        let energy = try MediaEngine.audioEnergy(folder.appendingPathComponent("audio.wav"))
        project.clips = ClipSelector.select(captions: project.captions, energy: energy, duration: project.duration, target: 40, count: 5)
        assert(project.clips.count == 5)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(project).write(to: output, options: .atomic)
        let roundtrip = try JSONDecoder().decode(Project.self, from: Data(contentsOf: output))
        assert(roundtrip == project)
        print("PASS recovered episode: \(project.captions.count) captions, \(project.clips.count) clips, \(energy.count) seconds of audio")
        let runner = ProcessRunner(); runner.reset()
        let engine = MediaEngine(tools: tools, runner: runner)
        let info = try await engine.probe(project.sourceURL, directory: dir)
        assert(info.width == 1280 && info.height == 720 && info.duration > 2600)
        let clip = Clip(title: "Regression export", start: 2310, end: 2313, score: 0, reason: "Regression")
        let rendered = dir.appendingPathComponent("episode-export.mp4")
        try await Renderer(tools: tools, runner: runner).render(project: project, clip: clip, destination: rendered, directory: dir, preview: false)
        let media = try await engine.probe(rendered, directory: dir)
        assert(media.width == 1080 && media.height == 1920 && media.hasAudio && abs(media.duration - 3) < 0.15)
        print("PASS actual episode export 1080x1920 with captions and audio")
        let audio = dir.appendingPathComponent("sample.wav")
        _ = try await runner.run(tools.tool("ffmpeg"), ["-hide_banner","-loglevel","error","-nostdin","-y","-ss","2310","-i",project.sourcePath,"-t","10","-vn","-ac","1","-ar","16000","-c:a","pcm_s16le",audio.path], in: dir)
        let newCaptions = try await engine.transcribe(audio, language: "ru", directory: dir)
        assert(!newCaptions.isEmpty)
        let generated = try Data(contentsOf: dir.appendingPathComponent("transcript.json"))
        assert(String(data: generated, encoding: .utf8) != nil)
        let json = try JSONSerialization.jsonObject(with: generated) as! [String: Any]
        assert((json["transcription"] as! [[String: Any]]).allSatisfy { $0["tokens"] == nil })
        print("PASS new speech recognition emits UTF-8 JSON without raw token data: \(newCaptions.count) captions")
    }
}
