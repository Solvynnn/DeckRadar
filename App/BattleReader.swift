import Foundation
import Vision

struct Opponent: Equatable {
    var name: String
    var clan: String?
}

struct TextLine {
    let text: String
    let minX: Double
    let midX: Double
    /// Центр строки от верха экрана в долях ширины экрана.
    let y: Double
}

enum BattleReader {
    /// nil: таймера нет, значит сейчас не катка.
    static func read(jpeg: Data) -> Opponent? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US", "ru-RU", "uk-UA"]
        try? VNImageRequestHandler(data: jpeg, options: [:]).perform([request])
        let found: [VNRecognizedTextObservation] = request.results ?? []
        let lines: [TextLine] = found.compactMap { item in
            guard let best = item.topCandidates(1).first else { return nil }
            let box = item.boundingBox
            return TextLine(text: best.string, minX: Double(box.minX), midX: Double(box.midX),
                            y: (1 - Double(box.midY)) * Link.stripRatio)
        }
        return parse(lines)
    }

    /// Таймер справа вверху. Ник слева чуть выше цифр таймера, клан чуть ниже.
    static func parse(_ lines: [TextLine]) -> Opponent? {
        let timer = lines.first { line in
            line.midX > 0.78 && line.text.range(of: #"\d\s?[:.]\s?\d\d"#, options: .regularExpression) != nil
        }
        guard let timer else { return nil }
        let left = lines.filter { $0.minX > 0.04 && $0.minX < 0.25 && $0.midX < 0.5 }
        let name = nearest(left, to: timer.y - 0.032, within: 0.022)
        guard let name, normalize(name.text).count >= 1 else { return nil }
        let clan = nearest(left, to: timer.y + 0.014, within: 0.022)
        return Opponent(name: name.text, clan: clan?.text)
    }

    private static func nearest(_ lines: [TextLine], to y: Double, within limit: Double) -> TextLine? {
        lines.filter { abs($0.y - y) <= limit }.min { abs($0.y - y) < abs($1.y - y) }
    }

    /// Одинаковый вид для ников: без регистра, цветных тегов, эмодзи и пробелов.
    static func normalize(_ text: String) -> String {
        let plain = text.replacingOccurrences(of: #"</?c\w*>"#, with: "", options: .regularExpression)
        let folded = plain.precomposedStringWithCompatibilityMapping.lowercased()
        return String(folded.filter { $0.isLetter || $0.isNumber })
    }

    /// 1 = одинаковые, 0 = ничего общего.
    static func similarity(_ first: String, _ second: String) -> Double {
        let a = Array(normalize(first)), b = Array(normalize(second))
        if a.isEmpty || b.isEmpty { return first == second ? 1 : 0 }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var corner = row[0]
            row[0] = i
            for j in 1...b.count {
                let change = corner + (a[i - 1] == b[j - 1] ? 0 : 1)
                corner = row[j]
                row[j] = min(change, row[j] + 1, row[j - 1] + 1)
            }
        }
        return 1 - Double(row[b.count]) / Double(max(a.count, b.count))
    }
}
