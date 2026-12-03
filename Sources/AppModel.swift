import Foundation
import SwiftUI
import AppKit
import AVKit
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    @Published var project = Project()
    @Published var selectedClipID: UUID?
    @Published var inputLink = ""
    @Published var language = "ru"
    @Published var targetLength: Double = 40
    @Published var clipCount = 5
    @Published var busy = false
    @Published var status = "Готов к работе"
    @Published var detail = "Все этапы обработки — на вашем Mac"
    @Published var progress: Double = 0
    @Published var errorMessage: String?
    @Published var previewURL: URL?
    @Published var previewDirty = false
    @Published var currentTime: Double = 0
    @Published var playing = false
    @Published var player = AVPlayer()
    @Published var lastExport: URL?
    @Published var projectFile: URL?
    @Published var recentProjects: [String] = []
    @Published var recentNames: [String: String] = [:]
    @Published var captionSearch = ""
    @Published var activeInspector = 0
    @Published var hasAudio = true

    let tools = Tools()
    let runner = ProcessRunner()
    private var operation: Task<Void, Never>?
    private var autosave: Task<Void, Never>?
    private var observer: Any?
    private var suppressSave = false
    private var prevention: NSObjectProtocol?
    private var engine: MediaEngine { MediaEngine(tools: tools, runner: runner) }
    private var renderer: Renderer { Renderer(tools: tools, runner: runner) }
    var selectedClip: Clip? { project.clips.first { $0.id == selectedClipID } }
    var hasSource: Bool { !project.sourcePath.isEmpty }
    var sourceTime: Double { (selectedClip?.start ?? 0) + currentTime }
    var currentCaption: Caption? { project.captions.first { $0.start <= sourceTime && $0.end > sourceTime } }
    var clipCaptionIndices: [Int] {
        guard let clip = selectedClip else { return [] }
        return project.captions.indices.filter { project.captions[$0].end > clip.start && project.captions[$0].start < clip.end && (captionSearch.isEmpty || project.captions[$0].text.localizedCaseInsensitiveContains(captionSearch)) }
    }
    var support: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ClipNest", isDirectory: true) }
    var directory: URL { support.appendingPathComponent("Projects/\(project.id.uuidString)", isDirectory: true) }

    init() {
        recentProjects = Foundation.UserDefaults.standard.stringArray(forKey: "recentProjects") ?? []
        recentNames = Foundation.UserDefaults.standard.dictionary(forKey: "recentNames") as? [String: String] ?? [:]
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                self.currentTime = max(0, time.seconds.isFinite ? time.seconds : 0)
                self.playing = self.player.rate > 0
            }
        }
    }

    private func perform(_ title: String, _ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true; status = title; progress = 0; runner.reset(); player.pause(); playing = false
        prevention = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Обработка видео ClipNest")
        operation = Task {
            do { try tools.verify(); try await work() }
            catch is CancellationError { status = "Операция отменена"; detail = "Проект сохранён. Можно продолжить работу." }
            catch { status = "Не удалось завершить операцию"; errorMessage = error.localizedDescription; detail = "Подробности доступны в сообщении об ошибке" }
            busy = false
            if let prevention { ProcessInfo.processInfo.endActivity(prevention); self.prevention = nil }
            operation = nil
        }
    }
    func cancel() { operation?.cancel(); runner.cancel() }
    func fail(_ error: Error) { errorMessage = error.localizedDescription }
    func chooseSource() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "Выберите видео"; panel.allowedContentTypes = [.movie, .video, .mpeg4Movie, .quickTimeMovie, UTType(filenameExtension: "mkv") ?? .data, UTType(filenameExtension: "webm") ?? .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { importSource(url) }
    }
    func importSource(_ url: URL) {
        guard !busy else { return }
        perform("Открываю видео…") { [self] in
            try await loadSource(url, name: url.lastPathComponent)
            status = "Видео загружено"; detail = "Нажмите «Найти моменты», чтобы создать нарезки и субтитры."; progress = 1
        }
    }
    private func loadSource(_ url: URL, name: String, projectID: UUID? = nil) async throws {
        let id = projectID ?? UUID()
        let dir = support.appendingPathComponent("Projects/\(id.uuidString)")
        let info = try await engine.probe(url, directory: dir)
        suppressSave = true
        var newProject = Project()
        newProject.id = id; newProject.sourcePath = url.path; newProject.sourceName = name; newProject.duration = info.duration; newProject.width = info.width; newProject.height = info.height
        project = newProject; hasAudio = info.hasAudio; selectedClipID = nil; projectFile = nil; previewURL = nil
        let clip = Clip(title: "Исходный фрагмент", start: 0, end: min(info.duration, targetLength), score: 0, reason: "Ручной фрагмент")
        project.clips = [clip]; selectedClipID = clip.id
        suppressSave = false
        try saveAutomatically()
        try await makePreview()
    }
    func importLink() {
        guard !busy else { return }
        do { _ = try MediaEngine.validateURL(inputLink) } catch { fail(error); return }
        let link = inputLink
        perform("Загружаю видео…") { [self] in
            detail = "Загрузка YouTube / Twitch. Для длинных записей это может занять время."
            let id = UUID(); let dir = support.appendingPathComponent("Projects/\(id.uuidString)")
            let url = try await engine.download(link, directory: dir)
            try Task.checkCancellation()
            try await loadSource(url, name: "Видео по ссылке", projectID: id)
            status = "Видео загружено"; detail = "Теперь можно найти моменты и распознать речь."; progress = 1
        }
    }
    func analyze() {
        guard hasSource else { return }
        perform("Подготавливаю звук…") { [self] in
            let source = project.sourceURL; let dir = directory
            detail = "Извлекаю аудиодорожку для распознавания речи"; progress = 0.08
            let audio = try await engine.extractAudio(source, directory: dir)
            try Task.checkCancellation()
            status = "Распознаю речь…"; detail = "Whisper работает локально. Длительность зависит от длины видео."; progress = 0.25
            let captions = try await engine.transcribe(audio, language: language, directory: dir)
            try Task.checkCancellation()
            status = "Выбираю моменты…"; detail = "Оцениваю речь, паузы и всплески звука"; progress = 0.72
            let energy = try await Task.detached { try MediaEngine.audioEnergy(audio) }.value
            try Task.checkCancellation()
            let duration = project.duration; let target = targetLength; let count = clipCount
            let clips = await Task.detached { ClipSelector.select(captions: captions, energy: energy, duration: duration, target: target, count: count) }.value
            try Task.checkCancellation()
            project.captions = captions; project.clips = clips; selectedClipID = clips.first?.id
            try await assignTitles(ids: clips.map(\.id))
            try saveAutomatically()
            progress = 0.85; status = "Создаю предпросмотр…"
            try await makePreview()
            status = "Найдено моментов: \(clips.count)"
            detail = captions.isEmpty ? "Речь не распознана. Моменты выбраны по звуку; субтитры можно добавить вручную." : "Проверьте текст и границы перед экспортом. Рейтинг отражает активность речи и звука."
            progress = 1
        }
    }
    func selectClip(_ id: UUID) {
        guard !busy, id != selectedClipID else { return }
        selectedClipID = id; captionSearch = ""
        refreshPreview()
    }
    func refreshPreview() {
        guard selectedClip != nil else { return }
        perform("Создаю предпросмотр…") { [self] in
            detail = "Рендер кадра 9:16. Цвет и текст субтитров меняются сразу."; progress = 0.4
            try await makePreview()
            progress = 1; status = "Предпросмотр готов"; detail = "Оформление субтитров применяется к готовому экспорту"
        }
    }
    private func makePreview() async throws {
        guard let clip = selectedClip else { return }
        let dir = directory.appendingPathComponent("preview-\(UUID().uuidString)")
        let output = dir.appendingPathComponent("preview.mp4")
        try await renderer.render(project: project, clip: clip, destination: output, directory: dir, preview: true, includeSubtitles: false)
        try Task.checkCancellation()
        player.replaceCurrentItem(with: AVPlayerItem(url: output))
        previewURL = output; currentTime = 0; previewDirty = false
        // Only one preview is retained per project.
        if let contents = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for old in contents where old.lastPathComponent.hasPrefix("preview-") && old != dir { try? FileManager.default.removeItem(at: old) }
        }
    }
    func togglePlayback() {
        guard previewURL != nil else { return }
        if player.rate > 0 { player.pause(); playing = false }
        else {
            if currentTime >= (selectedClip?.duration ?? 0) - 0.08 { seek(0) }
            player.play(); playing = true
        }
    }
    func seek(_ time: Double) { player.seek(to: CMTime(seconds: max(0, min(selectedClip?.duration ?? 0, time)), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
    func seekCaption(_ caption: Caption) { seek(caption.start - (selectedClip?.start ?? 0)) }
    func addManualClip() {
        guard hasSource, !busy else { return }
        let start = min(max(0, sourceTime), max(0, project.duration - min(targetLength, project.duration)))
        let clip = Clip(title: "Мой фрагмент \(project.clips.count + 1)", start: start, end: min(project.duration, start + targetLength), score: 0, reason: "Выбран вручную")
        project.clips.append(clip); selectedClipID = clip.id
        perform("Добавляю фрагмент…") { [self] in
            try await assignTitles(ids: [clip.id])
            try saveAutomatically()
            try await makePreview()
            progress = 1; status = "Фрагмент добавлен"; detail = "Название создано по речи внутри фрагмента"
        }
    }
    private func assignTitles(ids: [UUID]) async throws {
        let generator = ClipTitleGenerator(tools: tools, runner: runner)
        let captions = project.captions
        for (number, id) in ids.enumerated() {
            try Task.checkCancellation()
            guard let clip = project.clips.first(where: { $0.id == id }) else { continue }
            status = "Создаю название \(number + 1) из \(ids.count)…"
            detail = "Читаю речь во всём фрагменте. Обработка остаётся на Mac."
            let folder = directory.appendingPathComponent("title-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            let title = try await generator.generate(clip: clip, captions: captions, directory: folder)
            try Task.checkCancellation()
            if let index = project.clips.firstIndex(where: { $0.id == id }) {
                project.clips[index].title = title
                project.clips[index].titleMethod = "local-summary-v1"
            }
            progress = 0.76 + 0.08 * Double(number + 1) / Double(max(1, ids.count))
        }
    }
    func updateSelectedTitle(_ title: String) {
        guard !busy, let index = project.clips.firstIndex(where: { $0.id == selectedClipID }) else { return }
        project.clips[index].title = String(title.prefix(150))
        project.clips[index].titleMethod = "manual"
    }
    func generateSelectedTitle() {
        guard let clip = selectedClip, !busy else { return }
        perform("Создаю название…") { [self] in
            try await assignTitles(ids: [clip.id]); try saveAutomatically()
            progress = 1; status = "Название готово"; detail = "Можно отредактировать его в поле «Название клипа»."
        }
    }
    func generateAllTitles() {
        guard !project.clips.isEmpty, !busy else { return }
        let ids = project.clips.map(\.id)
        perform("Создаю названия…") { [self] in
            try await assignTitles(ids: ids); try saveAutomatically()
            progress = 1; status = "Названия готовы"; detail = "Название каждого момента создано по его расшифровке."
        }
    }
    func deleteSelectedClip() {
        guard !busy else { return }
        project.clips.removeAll { $0.id == selectedClipID }
        selectedClipID = project.clips.first?.id
        if selectedClipID != nil { refreshPreview() } else { previewURL = nil; player.replaceCurrentItem(with: nil) }
    }
    func updateClipRange(start: Double? = nil, end: Double? = nil) {
        guard start?.isFinite != false, end?.isFinite != false, let i = project.clips.firstIndex(where: { $0.id == selectedClipID }) else { return }
        if let start { project.clips[i].start = min(max(0, start), project.clips[i].end - 0.5) }
        if let end { project.clips[i].end = min(project.duration, max(project.clips[i].start + 0.5, end)) }
        previewDirty = true
    }
    func addCaption() {
        guard let clip = selectedClip else { return }
        let start = min(sourceTime, max(clip.start, clip.end - 0.5))
        project.captions.append(Caption(start: start, end: min(clip.end, start + 2), text: "Новый субтитр"))
        project.captions.sort { $0.start < $1.start }
    }
    func deleteCaption(_ id: UUID) { project.captions.removeAll { $0.id == id } }
    func projectChanged(from old: Project) {
        guard !suppressSave else { return }
        if old.framing != project.framing { previewDirty = true }
        autosave?.cancel()
        autosave = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, hasSource else { return }
            do { try saveAutomatically() } catch { status = "Не удалось сохранить проект"; detail = error.localizedDescription }
        }
    }
    private func saveAutomatically() throws {
        guard hasSource else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = projectFile ?? directory.appendingPathComponent("project.clipnest")
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(project).write(to: target, options: .atomic)
        remember(target)
    }
    func saveAs() {
        guard hasSource else { return }
        let panel = NSSavePanel(); panel.title = "Сохранить проект"; panel.nameFieldStringValue = "\(project.sourceName).clipnest"; panel.allowedContentTypes = [UTType(filenameExtension: "clipnest") ?? .json]
        if panel.runModal() == .OK, let url = panel.url {
            projectFile = url
            do { try saveAutomatically(); status = "Проект сохранён" } catch { fail(error) }
        }
    }
    private func remember(_ url: URL) {
        recentProjects.removeAll { $0 == url.path }; recentProjects.insert(url.path, at: 0); recentProjects = Array(recentProjects.prefix(6))
        recentNames[url.path] = project.sourceName
        Foundation.UserDefaults.standard.set(recentNames, forKey: "recentNames")
        Foundation.UserDefaults.standard.set(recentProjects, forKey: "recentProjects")
    }
    func openProjectPanel() {
        guard !busy else { return }
        let panel = NSOpenPanel(); panel.title = "Открыть проект ClipNest"; panel.allowedContentTypes = [UTType(filenameExtension: "clipnest") ?? .json]
        if panel.runModal() == .OK, let url = panel.url { openProject(url) }
    }
    func openProject(_ url: URL) {
        perform("Открываю проект…") { [self] in
            let loaded = try JSONDecoder().decode(Project.self, from: Data(contentsOf: url))
            guard loaded.version == 1, loaded.sourcePath.hasPrefix("/"), loaded.duration.isFinite, loaded.duration > 0,
                  loaded.clips.allSatisfy({ $0.start.isFinite && $0.end.isFinite && $0.start >= 0 && $0.end > $0.start && $0.end <= loaded.duration + 0.1 }),
                  loaded.captions.allSatisfy({ $0.start.isFinite && $0.end.isFinite && $0.start >= 0 && $0.end > $0.start }),
                  loaded.style.fontSize.isFinite, (12...200).contains(loaded.style.fontSize), loaded.style.x.isFinite, loaded.style.y.isFinite,
                  (0...1).contains(loaded.style.x), (0...1).contains(loaded.style.y), loaded.style.outline.isFinite, (0...20).contains(loaded.style.outline),
                  [loaded.framing.horizontal, loaded.framing.cameraX, loaded.framing.cameraY, loaded.framing.cameraWidth, loaded.framing.cameraHeight].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
                throw AppFailure(message: "В проекте некорректные значения. Откройте исходное видео заново.")
            }
            guard FileManager.default.fileExists(atPath: loaded.sourcePath) else { throw AppFailure(message: "Исходник перемещён: \(loaded.sourcePath). Верните видео на прежнее место или импортируйте его заново.") }
            project = loaded; projectFile = url; selectedClipID = loaded.clips.first?.id
            remember(url); try await makePreview(); progress = 1; status = "Проект открыт"; detail = loaded.sourceName
        }
    }
    func exportSelected() {
        guard let clip = selectedClip, !busy else { return }
        let panel = NSSavePanel(); panel.title = "Экспорт 1080 × 1920"; panel.allowedContentTypes = [.mpeg4Movie]; panel.nameFieldStringValue = ClipFileNames.stem(clip.title) + ".mp4"
        if panel.runModal() == .OK, let url = panel.url { export(clips: [clip], destinations: [url]) }
    }
    func exportAll() {
        guard !project.clips.isEmpty, !busy else { return }
        let panel = NSOpenPanel(); panel.title = "Папка для готовых роликов"; panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            let batch = url.appendingPathComponent("ClipNest-\(Int(Date().timeIntervalSince1970))")
            do { try FileManager.default.createDirectory(at: batch, withIntermediateDirectories: true) } catch { fail(error); return }
            let destinations = ClipFileNames.batch(project.clips).map { batch.appendingPathComponent($0) }
            export(clips: project.clips, destinations: destinations)
        }
    }
    private func export(clips: [Clip], destinations: [URL]) {
        let snapshot = project
        perform("Экспортирую видео…") { [self] in
            for (i, clip) in clips.enumerated() {
                try Task.checkCancellation()
                status = "Экспорт \(i + 1) из \(clips.count)"; detail = "1080 × 1920 · H.264 · субтитры в видео"; progress = Double(i) / Double(clips.count)
                let dir = directory.appendingPathComponent("export-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: dir) }
                let monitor = Task { @MainActor in
                    while !Task.isCancelled {
                        if let data = try? String(contentsOf: dir.appendingPathComponent("progress.txt"), encoding: .utf8), let last = data.components(separatedBy: "\n").last(where: { $0.hasPrefix("out_time_us=") }), let us = Double(last.dropFirst(12)) {
                            progress = (Double(i) + min(0.99, us / 1_000_000 / clip.duration)) / Double(clips.count)
                        }
                        try? await Task.sleep(for: .milliseconds(400))
                    }
                }
                do { try await renderer.render(project: snapshot, clip: clip, destination: destinations[i], directory: dir, preview: false) }
                catch { monitor.cancel(); throw error }
                monitor.cancel()
                lastExport = destinations[i]
                // Optional sidecar text is useful for further edits in other software.
                try? Renderer.srt(project: snapshot, clip: clip).write(to: destinations[i].deletingPathExtension().appendingPathExtension("srt"), atomically: true, encoding: .utf8)
            }
            progress = 1; status = "Экспорт завершён"; detail = "Сохранено роликов: \(clips.count). Рядом находятся файлы субтитров .srt."
        }
    }
    func revealExport() { if let lastExport { NSWorkspace.shared.activateFileViewerSelecting([lastExport]) } }
    func revealCache() { NSWorkspace.shared.open(support) }
}
