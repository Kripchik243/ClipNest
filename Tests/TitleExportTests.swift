import Foundation

@main struct TitleExportTests {
    static func main() async throws {
        let args = CommandLine.arguments
        let tools = Tools(root: URL(fileURLWithPath: args[1]))
        let project = try JSONDecoder().decode(Project.self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
        let folder = URL(fileURLWithPath: args[3]); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var clip = project.clips[0]; clip.end = min(clip.end, clip.start + 3)
        let output = folder.appendingPathComponent(ClipFileNames.stem(clip.title) + ".mp4")
        let runner = ProcessRunner(); runner.reset()
        try await Renderer(tools: tools, runner: runner).render(project: project, clip: clip, destination: output, directory: folder, preview: false)
        let text = try await runner.run(tools.tool("ffprobe"), ["-v","error","-show_entries","format_tags=title","-of","json",output.path], in: folder)
        let json = try JSONSerialization.jsonObject(with: Data(text.utf8)) as! [String: Any]
        let format = json["format"] as! [String: Any]; let tags = format["tags"] as! [String: Any]
        assert(tags["title"] as? String == clip.title)
        assert(output.lastPathComponent == ClipFileNames.stem(clip.title) + ".mp4")
        assert(FileManager.default.fileExists(atPath: output.path))
        print("PASS named MP4 export and embedded title metadata: \(output.lastPathComponent)")
    }
}
