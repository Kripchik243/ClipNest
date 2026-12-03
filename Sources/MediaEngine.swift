import Foundation

struct MediaInfo { var duration: Double; var width: Int; var height: Int; var hasAudio: Bool }

struct MediaEngine {
    let tools: Tools
    let runner: ProcessRunner

    func probe(_ source: URL, directory: URL) async throws -> MediaInfo {
        let result = try await runner.run(tools.tool("ffprobe"), ["-v", "error", "-show_format", "-show_streams", "-of", "json", source.path], in: directory, logName: "probe.log")
        guard let data = result.data(using: .utf8), let json = try JSONSerialization.jsonObject(with: data) as? [String: Any], let streams = json["streams"] as? [[String: Any]], let video = streams.first(where: { $0["codec_type"] as? String == "video" }) else {
            throw AppFailure(message: "В файле не найдена видеодорожка.")
        }
        let format = json["format"] as? [String: Any] ?? [:]
        let duration = Double(format["duration"] as? String ?? video["duration"] as? String ?? "0") ?? 0
        guard duration.isFinite && duration > 0 else { throw AppFailure(message: "Не удалось определить длительность. Выберите сохранённый видеофайл или запись трансляции.") }
        var width = video["width"] as? Int ?? 1920
        var height = video["height"] as? Int ?? 1080
        let sides = video["side_data_list"] as? [[String: Any]] ?? []
        let rotation = sides.compactMap { $0["rotation"] as? Int }.first ?? 0
        if abs(rotation) % 180 == 90 { swap(&width, &height) }
        return MediaInfo(duration: duration, width: width, height: height, hasAudio: streams.contains { $0["codec_type"] as? String == "audio" })
    }

    static func validateURL(_ input: String) throws -> URL {
        guard let url = URL(string: input.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https", let host = url.host?.lowercased(), ["youtube.com", "youtu.be", "twitch.tv"].contains(where: { host == $0 || host.hasSuffix("." + $0) }) else {
            throw AppFailure(message: "Вставьте HTTPS-ссылку на YouTube или Twitch (запись или клип).")
        }
        return url
    }

    func download(_ input: String, directory: URL) async throws -> URL {
        let url = try Self.validateURL(input)
        let result = try await runner.run(tools.tool("yt-dlp"), [
            "--ignore-config", "--no-playlist", "--no-progress", "--newline", "--no-colors", "--socket-timeout", "30", "--retries", "3",
            "--match-filters", "!is_live", "--js-runtimes", "deno:" + tools.tool("deno").path,
            "--ffmpeg-location", tools.tool("ffmpeg").deletingLastPathComponent().path,
            "-f", "bv*[height<=1080]+ba/b[height<=1080]/best", "--merge-output-format", "mp4", "--remux-video", "mp4",
            "-o", directory.appendingPathComponent("source.%(ext)s").path, "--print", "after_move:filepath", "--", url.absoluteString
        ], in: directory, logName: "download.log")
        if let path = result.split(separator: "\n").map(String.init).last(where: { $0.hasPrefix("/") && FileManager.default.fileExists(atPath: $0) }) { return URL(fileURLWithPath: path) }
        throw AppFailure(message: "Видео не загружено. Проверьте, что ссылка доступна без входа в аккаунт и ведёт на завершённую запись.")
    }

    func extractAudio(_ source: URL, directory: URL) async throws -> URL {
        let wav = directory.appendingPathComponent("audio.wav")
        _ = try await runner.run(tools.tool("ffmpeg"), ["-hide_banner", "-loglevel", "error", "-nostdin", "-y", "-i", source.path, "-vn", "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", wav.path], in: directory, logName: "audio.log")
        return wav
    }

    func transcribe(_ audio: URL, language: String, directory: URL) async throws -> [Caption] {
        let output = directory.appendingPathComponent("transcript")
        // CPU + Accelerate is reliable even when Metal is unavailable. No server or API key is used.
        _ = try await runner.run(tools.tool("whisper-cli"), ["-m", tools.model.path, "-f", audio.path, "-l", language, "-oj", "-of", output.path, "-ml", "1", "-sow", "-np", "-ng", "-t", "\(max(2, min(8, ProcessInfo.processInfo.activeProcessorCount - 2)))"], in: directory, logName: "speech.log")
        let data = try Data(contentsOf: output.appendingPathExtension("json"))
        return try Self.parseTranscript(data)
    }

    static func parseTranscript(_ data: Data) throws -> [Caption] {
        // Older full-JSON whisper output can contain incomplete UTF-8 byte tokens.
        // Segment text remains valid, but Foundation rejects the entire document.
        // Repair invalid byte sequences before parsing; ignored raw tokens must not
        // prevent importing the correctly recognized segment text and timestamps.
        let repaired = Data(String(decoding: data, as: UTF8.self).utf8)
        let document: Any
        do { document = try JSONSerialization.jsonObject(with: repaired) }
        catch { throw AppFailure(message: "Не удалось прочитать созданную расшифровку речи. Исходное видео не связано с этой ошибкой. Попробуйте распознать речь заново.") }
        guard let json = document as? [String: Any], let segments = json["transcription"] as? [[String: Any]] else { throw AppFailure(message: "В результате распознавания речи отсутствуют строки субтитров.") }
        var words: [Caption.Word] = []
        for segment in segments {
            let text = (segment["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !text.hasPrefix("["), let offsets = segment["offsets"] as? [String: Any] else { continue }
            let start = (offsets["from"] as? Double ?? 0) / 1000
            let end = (offsets["to"] as? Double ?? 0) / 1000
            guard start.isFinite, end.isFinite, end > start else { continue }
            let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
            for (i, part) in parts.enumerated() {
                let step = (end - start) / Double(max(1, parts.count))
                words.append(.init(text: part, start: start + Double(i) * step, end: start + Double(i + 1) * step))
            }
        }
        var captions: [Caption] = []
        var group: [Caption.Word] = []
        func flush() {
            guard let first = group.first, let last = group.last else { return }
            captions.append(Caption(start: first.start, end: last.end, text: group.map(\.text).joined(separator: " "), words: group))
            group.removeAll()
        }
        for word in words {
            if let last = group.last, word.start - last.end > 0.55 { flush() }
            if group.count >= 5 || group.map(\.text).joined(separator: " ").count + word.text.count > 34 { flush() }
            group.append(word)
            if word.text.last.map({ ".!?…".contains($0) }) == true { flush() }
        }
        flush()
        return captions
    }

    static func audioEnergy(_ wav: URL) throws -> [Double] {
        let handle = try FileHandle(forReadingFrom: wav)
        defer { try? handle.close() }
        let header = try handle.read(upToCount: 4096) ?? Data()
        guard header.count > 44 else { return [] }
        var offset = 12
        var dataOffset: Int?
        while offset + 8 <= header.count {
            let name = String(data: header[offset..<(offset + 4)], encoding: .ascii)
            let size = Int(header.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self) }.littleEndian)
            if name == "data" { dataOffset = offset + 8; break }
            offset += 8 + size + size % 2
        }
        guard let dataOffset else { return [] }
        try handle.seek(toOffset: UInt64(dataOffset))
        var result: [Double] = []
        while let chunk = try handle.read(upToCount: 32000), !chunk.isEmpty {
            let count = chunk.count / 2
            if count == 0 { break }
            let sum: Double = chunk.withUnsafeBytes { bytes in
                var total: Double = 0
                for i in 0..<count { let x = Double(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768; total += x * x }
                return total
            }
            result.append(sqrt(sum / Double(count)))
        }
        return result
    }
}

enum ClipSelector {
    static func select(captions: [Caption], energy: [Double], duration: Double, target: Double, count: Int) -> [Clip] {
        guard duration > 0 else { return [] }
        let length = min(duration, max(5, target))
        let captions = captions.sorted { $0.start < $1.start }
        let maxCaptionLength = captions.map { $0.end - $0.start }.max() ?? 0
        func nearby(_ low: Double, _ high: Double) -> [Caption] {
            func bound(_ time: Double) -> Int {
                var lo = 0; var hi = captions.count
                while lo < hi { let mid = (lo + hi) / 2; if captions[mid].start < time { lo = mid + 1 } else { hi = mid } }
                return lo
            }
            return Array(captions[bound(low)..<bound(high)])
        }
        var starts: Set<Int> = [0, Int(max(0, duration - length))]
        if duration > length { for t in stride(from: 0.0, through: duration - length, by: max(3, length / 5)) { starts.insert(Int(t)) } }
        for (i, c) in captions.enumerated() where c.start <= duration - length {
            if i == 0 || c.start - captions[i - 1].end > 0.6 || captions[i - 1].text.last.map({ ".!?…".contains($0) }) == true { starts.insert(max(0, Int(c.start - 0.2))) }
        }
        let mean = energy.isEmpty ? 0.02 : energy.reduce(0, +) / Double(energy.count)
        let deviation = max(0.005, sqrt(energy.reduce(0) { $0 + pow($1 - mean, 2) } / Double(max(1, energy.count))))
        var candidates: [Clip] = starts.map { start in
            var a = Double(start)
            if let preceding = nearby(a - 2.5, a + 0.01).last { a = max(0, preceding.start - 0.1) }
            var end = min(duration, a + length)
            let boundaries = nearby(a + length * 0.8 - maxCaptionLength, min(duration, a + length * 1.12) + 0.01).filter { $0.end >= a + length * 0.8 && $0.end <= min(duration, a + length * 1.12) && $0.text.last.map({ ".!?…".contains($0) }) == true }
            if let boundary = boundaries.min(by: { abs($0.end - end) < abs($1.end - end) }) { end = min(duration, boundary.end + 0.15) }
            let spoken = nearby(a - maxCaptionLength, end).filter { $0.end > a && $0.start < end }
            let text = spoken.map(\.text).joined(separator: " ")
            let lo = min(energy.count, max(0, Int(a)))
            let hi = min(energy.count, max(lo, Int(ceil(end))))
            let levels = Array(energy[lo..<hi])
            let average = levels.reduce(0, +) / Double(max(1, levels.count))
            let peak = levels.max() ?? mean
            let density = Double(text.split(separator: " ").count) / max(1, end - a)
            let hooks = ["почему", "смотри", "представь", "никогда", "впервые", "невозможно", "что за", "серьёзно", "победа", "капец", "why", "never", "wow", "look"]
            let bonus = Double(hooks.filter { text.lowercased().contains($0) }.count) * 0.35
            let score = (average - mean) / deviation * 1.3 + (peak - mean) / deviation * 0.7 + min(3, density) * 0.65 + bonus
            let title = text.split(separator: " ").prefix(8).joined(separator: " ")
            let reason = density > 1.5 ? "Плотная речь · активный звук" : "Всплески звука · завершённый фрагмент"
            return Clip(title: title.isEmpty ? "Момент \(clockText(a))" : title, start: a, end: end, score: score, reason: reason)
        }
        candidates.sort { $0.score > $1.score }
        let minScore = candidates.map(\.score).min() ?? 0
        let maxScore = candidates.map(\.score).max() ?? 1
        var selected: [Clip] = []
        for var candidate in candidates {
            guard !selected.contains(where: { max(0, min($0.end, candidate.end) - max($0.start, candidate.start)) > min($0.duration, candidate.duration) * 0.15 }) else { continue }
            candidate.score = maxScore > minScore ? 50 + (candidate.score - minScore) / (maxScore - minScore) * 45 : 75
            selected.append(candidate)
            if selected.count >= max(1, count) { break }
        }
        return selected
    }
}
