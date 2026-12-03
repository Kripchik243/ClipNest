import Foundation

@main struct ClipTitleTests {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 5 else { fatalError("Usage: ClipTitleTests resources inputProject outputProject workDirectory") }
        let root = URL(fileURLWithPath: args[1]); let input = URL(fileURLWithPath: args[2]); let output = URL(fileURLWithPath: args[3]); let dir = URL(fileURLWithPath: args[4])
        assert(ClipFileNames.stem("../Название/сцены: тест\\новый\nролик") == "Название сцены тест новый ролик")
        assert(ClipFileNames.stem("../\\:\n") == "ClipNest")
        assert(ClipFileNames.stem(String(repeating: "🎥", count: 100)).utf8.count <= 180)
        assert(ClipFileNames.stem(String(repeating: "Я", count: 200)).utf8.count <= 180)
        let parsed = try ClipTitleGenerator.parseTitle("\n{\"title\":\"  Ссора   из-за ключей  \"}\n[end of text]")
        assert(parsed == "Ссора из-за ключей")
        do { _ = try ClipTitleGenerator.parseTitle("not JSON"); fatalError("Accepted invalid response") } catch is AppFailure { }
        let test = Clip(title: "", start: 10, end: 20, score: 0, reason: "")
        let text = ClipTitleGenerator.transcript(for: test, captions: [.init(start: 0, end: 5, text: "Лишний сюжет"), .init(start: 12, end: 14, text: "Важное событие"), .init(start: 25, end: 27, text: "Ещё лишний сюжет")])
        assert(text == "Важное событие")
        var project = try JSONDecoder().decode(Project.self, from: Data(contentsOf: input))
        let names = ClipFileNames.batch([test, test]); assert(names[0] != names[1])
        assert(ClipTitleGenerator.hasRecognitionLoop(clip: test, captions: [.init(start: 10, end: 20, text: String(repeating: "Давай! ", count: 80))]))
        assert(!ClipTitleGenerator.hasRecognitionLoop(clip: test, captions: [.init(start: 10, end: 20, text: "Соседка обнаружила тело и позвала на помощь")]))
        let oldJSON = try Data(contentsOf: input)
        assert(!String(decoding: oldJSON, as: UTF8.self).isEmpty)
        let previous = project
        let runner = ProcessRunner(); runner.reset()
        let generator = ClipTitleGenerator(tools: Tools(root: root), runner: runner)
        let story = [Caption(start: 10, end: 20, text: "Добрый день, рада вас видеть. Мы немного поговорили о погоде. Потом Оля поняла, что потеряла ключи и не может попасть домой. Она попросила отца приехать и открыть дверь.")]
        let sceneTitle = try await generator.generate(clip: test, captions: story, directory: dir.appendingPathComponent("known-scene"))
        assert(sceneTitle.lowercased().contains("ключ") || sceneTitle.lowercased().contains("двер") || sceneTitle.lowercased().contains("дом"))
        print("KNOWN SCENE: \(sceneTitle)")
        let neutral = try await generator.generate(clip: test, captions: [], directory: dir.appendingPathComponent("neutral"))
        assert(neutral.contains("без разборчивой речи"))
        for i in project.clips.indices {
            let clip = project.clips[i]
            let title = try await generator.generate(clip: clip, captions: project.captions, directory: dir.appendingPathComponent("title-\(i)"))
            assert(title.split(whereSeparator: \.isWhitespace).count >= 3 && title.count <= 100 && !title.contains("<|"))
            print("TITLE \(i + 1): \(title)")
            print("TRANSCRIPT: \(ClipTitleGenerator.transcript(for: clip, captions: project.captions))")
            project.clips[i].title = title; project.clips[i].titleMethod = "local-summary-v1"
        }
        assert(project.clips.count == previous.clips.count && project.captions == previous.captions)
        for i in project.clips.indices { assert(project.clips[i].id == previous.clips[i].id && project.clips[i].start == previous.clips[i].start && project.clips[i].end == previous.clips[i].end) }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        try encoder.encode(project).write(to: output, options: .atomic)
        let roundtrip = try JSONDecoder().decode(Project.self, from: Data(contentsOf: output)); assert(roundtrip == project)
        print("PASS semantic titles, legacy project compatibility, retained IDs/ranges/captions, JSON roundtrip, response validation, neutral no-speech title, safe and unique filenames")
        print(ClipFileNames.batch(project.clips).joined(separator: "\n"))
    }
}
