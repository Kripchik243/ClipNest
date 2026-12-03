import Foundation

@main
struct PipelineTests {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 5 else { fatalError("Usage: PipelineTests resources source transcript workDirectory") }
        let root = URL(fileURLWithPath: args[1]); let source = URL(fileURLWithPath: args[2]); let transcript = URL(fileURLWithPath: args[3]); let dir = URL(fileURLWithPath: args[4])
        let tools = Tools(root: root); try tools.verify()
        let runner = ProcessRunner(); runner.reset()
        let engine = MediaEngine(tools: tools, runner: runner)
        let info = try await engine.probe(source, directory: dir)
        assert(info.duration > 50 && info.width == 1080 && info.height == 1920 && info.hasAudio)
        let captions = try MediaEngine.parseTranscript(Data(contentsOf: transcript))
        assert(captions.count > 20 && captions.allSatisfy { $0.end > $0.start && !$0.text.isEmpty })
        let energy = try MediaEngine.audioEnergy(transcript.deletingLastPathComponent().appendingPathComponent("audio.wav"))
        assert(energy.count >= 50 && energy.contains { $0 > 0 })
        let selected = ClipSelector.select(captions: captions, energy: energy, duration: info.duration, target: 20, count: 3)
        assert(!selected.isEmpty && selected.allSatisfy { $0.start >= 0 && $0.end <= info.duration && $0.duration > 10 })
        for a in selected.indices { for b in selected.indices where b > a { assert(max(0, min(selected[a].end,selected[b].end)-max(selected[a].start,selected[b].start)) <= min(selected[a].duration,selected[b].duration)*0.15) } }
        let short = ClipSelector.select(captions: [], energy: [], duration: 0.3, target: 40, count: 5)
        assert(short.count == 1 && short[0].end == 0.3)
        do { _ = try MediaEngine.validateURL("https://youtube.com.evil.example/watch?v=1"); fatalError("Domain validator failed") } catch is AppFailure { }
        do { _ = try MediaEngine.validateURL("file:///etc/passwd"); fatalError("URL validator failed") } catch is AppFailure { }
        _ = try MediaEngine.validateURL("https://youtu.be/jNQXAC9IVRw")
        var project = Project(); project.sourcePath = source.path; project.duration = info.duration; project.width = info.width; project.height = info.height; project.captions = captions
        let clip = Clip(title: "Test", start: 0, end: 3, score: 80, reason: "Integration test")
        project.clips = [clip]
        project.style.fontSize = 68; project.style.y = 0.65; project.style.highlight = "B8A2FF"
        let ass = Renderer.ass(project: project, clip: clip)
        assert(ass.contains("\\pos(540,1248)") && ass.contains("Fontsize") && ass.contains("&HFFA2B8&"))
        let srt = Renderer.srt(project: project, clip: clip)
        assert(srt.contains(" --> "))
        let restored = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))
        assert(restored == project)
        for layout in VideoLayout.allCases {
            project.framing.layout = layout
            let folder = dir.appendingPathComponent("layout-\(layout.id)")
            let output = folder.appendingPathComponent("result.mp4")
            try await Renderer(tools: tools, runner: runner).render(project: project, clip: clip, destination: output, directory: folder, preview: layout != .reference)
            let rendered = try await engine.probe(output, directory: folder)
            assert(rendered.width == (layout == .reference ? 1080 : 360) && rendered.height == (layout == .reference ? 1920 : 640))
            assert(abs(rendered.duration - 3) < 0.2 && rendered.hasAudio)
            print("PASS layout \(layout.rawValue): \(rendered.width)x\(rendered.height), \(rendered.duration)s + audio")
        }
        // Replacing an existing output must work without leaving a partial file.
        project.framing.layout = .fit
        let folder = dir.appendingPathComponent("replace")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let output = folder.appendingPathComponent("output.mp4")
        try Data("previous".utf8).write(to: output)
        try await Renderer(tools: tools, runner: runner).render(project: project, clip: clip, destination: output, directory: folder, preview: true)
        let outputData = try Data(contentsOf: output)
        assert(outputData.count > 1000)
        // Cancellation must leave an existing destination intact.
        runner.cancel()
        do { _ = try await engine.probe(source, directory: dir); fatalError("Cancellation failed") } catch is CancellationError { }
        runner.reset()
        let cancelFolder = dir.appendingPathComponent("cancel-running")
        try FileManager.default.createDirectory(at: cancelFolder, withIntermediateDirectories: true)
        let cancelOutput = cancelFolder.appendingPathComponent("existing.mp4")
        let sentinel = Data("keep this existing file".utf8)
        try sentinel.write(to: cancelOutput)
        let snapshot = project
        let longClip = Clip(title: "Cancel", start: 0, end: min(30, info.duration), score: 0, reason: "Cancel test")
        let job = Task { try await Renderer(tools: tools, runner: runner).render(project: snapshot, clip: longClip, destination: cancelOutput, directory: cancelFolder, preview: false) }
        try await Task.sleep(for: .milliseconds(100))
        runner.cancel()
        do { try await job.value; fatalError("Running cancellation failed") } catch is CancellationError { }
        let preserved = try Data(contentsOf: cancelOutput)
        assert(preserved == sentinel)
        print("PASS in-flight cancellation preserves existing output")
        print("PASS probe, transcript (\(captions.count) captions), energy (\(energy.count) seconds), non-overlapping highlights, short source, URL validation, project roundtrip, ASS, SRT, replacement, cancellation")
    }
}
