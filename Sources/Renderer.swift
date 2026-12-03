import Foundation

struct Renderer {
    let tools: Tools
    let runner: ProcessRunner

    static func layoutFilter(_ framing: Framing, width: Int, height: Int) -> String {
        let fit = "scale=\(width):\(height):force_original_aspect_ratio=decrease"
        let fill = "scale=\(width):\(height):force_original_aspect_ratio=increase,crop=\(width):\(height):x='(iw-ow)*\(framing.horizontal)':y='(ih-oh)/2'"
        switch framing.layout {
        case .reference:
            return "[0:v]split=2[bg][fg];[bg]scale=\(width):\(height):force_original_aspect_ratio=increase,crop=\(width):\(height),gblur=sigma=24,eq=brightness=-0.08[blur];[fg]\(fit)[front];[blur][front]overlay=(W-w)/2:(H-h)/2,setsar=1[base]"
        case .fill:
            return "[0:v]\(fill),setsar=1[base]"
        case .fit:
            return "[0:v]\(fit),pad=\(width):\(height):(ow-iw)/2:(oh-ih)/2:black,setsar=1[base]"
        case .streamer:
            let cameraH = (height * 36 / 100) / 2 * 2
            let gameH = height - cameraH
            let w = min(1, max(0.05, framing.cameraWidth))
            let h = min(1, max(0.05, framing.cameraHeight))
            let x = min(1-w, max(0, framing.cameraX))
            let y = min(1-h, max(0, framing.cameraY))
            return "[0:v]split=2[game][cam];[game]scale=\(width):\(gameH):force_original_aspect_ratio=increase,crop=\(width):\(gameH):x='(iw-ow)*\(framing.horizontal)':y='(ih-oh)/2',setsar=1[top];[cam]crop=w='trunc(iw*\(w)/2)*2':h='trunc(ih*\(h)/2)*2':x='trunc(iw*\(x)/2)*2':y='trunc(ih*\(y)/2)*2',scale=\(width):\(cameraH):force_original_aspect_ratio=increase,crop=\(width):\(cameraH),setsar=1[bottom];[top][bottom]vstack=inputs=2[base]"
        }
    }

    static func assColor(_ hex: String) -> String {
        let n = UInt64(hex, radix: 16) ?? 0xFFFFFF
        return String(format: "&H%02X%02X%02X&", n & 255, (n >> 8) & 255, (n >> 16) & 255)
    }
    static func assTime(_ seconds: Double) -> String {
        let n = max(0, Int((seconds * 100).rounded()))
        return String(format: "%d:%02d:%02d.%02d", n / 360000, n / 6000 % 60, n / 100 % 60, n % 100)
    }
    static func escapeText(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "＼").replacingOccurrences(of: "{", with: "(").replacingOccurrences(of: "}", with: ")").replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
    }
    static func ass(project: Project, clip: Clip) -> String {
        let style = project.style
        let base = assColor(style.color)
        let active = assColor(style.highlight)
        var result = """
        [Script Info]
        ScriptType: v4.00+
        PlayResX: 1080
        PlayResY: 1920
        WrapStyle: 0
        ScaledBorderAndShadow: yes
        [V4+ Styles]
        Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
        Style: Default,Arial,\(Int(style.fontSize)),\(base),\(active),&H00000000,&H80000000,-1,0,0,0,100,100,0,0,1,\(style.outline),0,5,45,45,0,1
        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        """ + "\n"
        guard style.enabled else { return result }
        let position = "{\\an5\\pos(\(Int(style.x * 1080)),\(Int(style.y * 1920)))}"
        for caption in project.captions where caption.end > clip.start && caption.start < clip.end {
            let words = caption.timedWords
            guard !words.isEmpty else { continue }
            let indices: [Int] = style.karaoke ? Array(words.indices) : [-1]
            for current in indices {
                let start = max(clip.start, current >= 0 ? words[current].start : caption.start)
                let end = min(clip.end, current >= 0 ? words[current].end : caption.end)
                guard end > start else { continue }
                let strings = words.enumerated().map { i, word -> String in
                    let text = escapeText(style.uppercase ? word.text.uppercased() : word.text)
                    return "{\\c\(i == current ? active : base)}" + text
                }
                result += "Dialogue: 0,\(assTime(start - clip.start)),\(assTime(end - clip.start)),Default,,0,0,0,,\(position)\(strings.joined(separator: " "))\n"
            }
        }
        return result
    }

    func render(project: Project, clip: Clip, destination: URL, directory: URL, preview: Bool, includeSubtitles: Bool = true) async throws {
        guard clip.start >= 0, clip.end > clip.start, clip.end <= project.duration + 0.1 else { throw AppFailure(message: "Некорректные границы фрагмента.") }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let width = preview ? 360 : 1080
        let height = preview ? 640 : 1920
        var filters = Self.layoutFilter(project.framing, width: width, height: height)
        if includeSubtitles && project.style.enabled && !project.captions.isEmpty {
            try Self.ass(project: project, clip: clip).write(to: directory.appendingPathComponent("captions.ass"), atomically: true, encoding: .utf8)
            filters += ";[base]ass=filename=captions.ass[out]"
        } else { filters += ";[base]null[out]" }
        let temporary = directory.appendingPathComponent("render.mp4")
        let args = ["-hide_banner", "-loglevel", "error", "-nostdin", "-y", "-ss", "\(clip.start)", "-i", project.sourcePath, "-t", "\(clip.duration)", "-filter_complex_threads", "2", "-filter_complex", filters, "-map", "[out]", "-map", "0:a?", "-c:v", "libx264", "-preset", preview ? "ultrafast" : "fast", "-crf", preview ? "26" : "20", "-threads", "4", "-r", "30", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", "-metadata", "title=" + clip.title, "-progress", directory.appendingPathComponent("progress.txt").path, temporary.path]
        _ = try await runner.run(tools.tool("ffmpeg"), args, in: directory, logName: "render.log")
        // A cancelled/failed encoder never replaces the user's chosen destination.
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) { _ = try fm.replaceItemAt(destination, withItemAt: temporary) }
        else { try fm.moveItem(at: temporary, to: destination) }
    }

    static func srt(project: Project, clip: Clip) -> String {
        func time(_ s: Double) -> String { let n = max(0, Int(s * 1000)); return String(format: "%02d:%02d:%02d,%03d", n / 3600000, n / 60000 % 60, n / 1000 % 60, n % 1000) }
        return project.captions.filter { $0.end > clip.start && $0.start < clip.end }.enumerated().map { i, c in
            "\(i + 1)\n\(time(max(0, c.start - clip.start))) --> \(time(min(clip.duration, c.end - clip.start)))\n\(c.text)\n"
        }.joined(separator: "\n")
    }
}
