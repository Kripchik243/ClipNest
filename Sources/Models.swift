import Foundation
import SwiftUI

struct Caption: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Double
    var end: Double
    var text: String
    var words: [Word] = []
    struct Word: Codable, Equatable { var text: String; var start: Double; var end: Double }
    var timedWords: [Word] {
        let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if words.count == parts.count && zip(words, parts).allSatisfy({ $0.text == $1 }) { return words }
        let total = Double(max(1, parts.reduce(0) { $0 + $1.count }))
        var t = start
        return parts.map { part in
            let duration = max(0.01, end - start) * Double(part.count) / total
            defer { t += duration }
            return Word(text: part, start: t, end: min(end, t + duration))
        }
    }
}

struct Clip: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var start: Double
    var end: Double
    var score: Double
    var reason: String
    var titleMethod: String? = nil
    var duration: Double { max(0, end - start) }
}

enum VideoLayout: String, Codable, CaseIterable, Identifiable {
    case reference = "Как в примере"
    case fill = "Заполнить кадр"
    case fit = "Вписать целиком"
    case streamer = "Игра + камера"
    var id: String { rawValue }
    var explanation: String {
        switch self {
        case .reference: return "Видео по центру, увеличенный размытый фон сверху и снизу."
        case .fill: return "Вертикальная обрезка. Ползунок смещает кадр влево и вправо."
        case .fit: return "Весь исходный кадр на чёрном фоне."
        case .streamer: return "Игра сверху и крупная камера снизу. Укажите область камеры в исходнике."
        }
    }
}

struct SubtitleStyle: Codable, Equatable {
    var color = "FFFFFF"
    var highlight = "FFE100"
    var fontSize: Double = 42
    var x: Double = 0.5
    var y: Double = 0.78
    var outline: Double = 3
    var uppercase = true
    var karaoke = true
    var enabled = true
}

struct Framing: Codable, Equatable {
    var layout: VideoLayout = .reference
    var horizontal: Double = 0.5
    var cameraX: Double = 0.75
    var cameraY: Double = 0.65
    var cameraWidth: Double = 0.24
    var cameraHeight: Double = 0.34
}

struct Project: Codable, Equatable {
    var version = 1
    var id = UUID()
    var sourcePath = ""
    var sourceName = ""
    var duration: Double = 0
    var width: Int = 1920
    var height: Int = 1080
    var captions: [Caption] = []
    var clips: [Clip] = []
    var style = SubtitleStyle()
    var framing = Framing()
    var sourceURL: URL { URL(fileURLWithPath: sourcePath) }
}

struct AppFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

func clockText(_ seconds: Double) -> String {
    let n = max(0, Int(seconds.isFinite ? seconds : 0))
    return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%02d:%02d", n / 60, n % 60)
}

extension Color {
    init(hex: String) {
        let n = UInt64(hex, radix: 16) ?? 0xFFFFFF
        self.init(.sRGB, red: Double((n >> 16) & 255) / 255, green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255, opacity: 1)
    }
    var hexString: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "FFFFFF" }
        return String(format: "%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
