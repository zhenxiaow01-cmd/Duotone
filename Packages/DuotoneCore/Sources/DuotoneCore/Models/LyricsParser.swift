import Foundation

/// Single word/syllable timing for karaoke-style verbatim lyrics (NetEase YRC / Apple Music).
public struct LyricWord: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let text: String
    public let startTime: TimeInterval
    public let duration: TimeInterval

    public var endTime: TimeInterval { startTime + duration }

    public init(id: Int, text: String, startTime: TimeInterval, duration: TimeInterval) {
        self.id = id
        self.text = text
        self.startTime = startTime
        self.duration = duration
    }
}

/// Timed lyric line with optional word-by-word timing and translated subtitle.
public struct LyricLine: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let startTime: TimeInterval
    public let duration: TimeInterval
    public let text: String
    public var translation: String?
    public var words: [LyricWord]

    public var endTime: TimeInterval { startTime + duration }

    public init(
        id: Int,
        startTime: TimeInterval,
        duration: TimeInterval,
        text: String,
        translation: String? = nil,
        words: [LyricWord] = []
    ) {
        self.id = id
        self.startTime = startTime
        self.duration = duration
        self.text = text
        self.translation = translation
        self.words = words
    }
}

/// Parses NetEase verbatim YRC lyrics, standard LRC lyrics, and aligned translations.
public enum LyricsParser {
    /// Parse either YRC (preferred) or LRC, merging optional translated LRC lines.
    public static func parse(yrc: String?, lrc: String?, translatedLrc: String? = nil) -> [LyricLine] {
        var lines: [LyricLine]
        if let yrc, !yrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsedYRC = parseYRC(yrc)
            if !parsedYRC.isEmpty {
                lines = parsedYRC
            } else if let lrc {
                lines = parseLRC(lrc)
            } else {
                lines = []
            }
        } else if let lrc {
            lines = parseLRC(lrc)
        } else {
            lines = []
        }

        if let translatedLrc, !translatedLrc.isEmpty, !lines.isEmpty {
            let translations = parseLRC(translatedLrc)
            lines = mergeTranslations(lines: lines, translations: translations)
        }
        return lines
    }

    /// Parse NetEase YRC format: `[startMs,durationMs](wordStartMs,wordDurMs,0)Word...`
    public static func parseYRC(_ raw: String) -> [LyricLine] {
        let linePattern = try? NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#)
        let wordPattern = try? NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)([^\(]*)"#)

        var result: [LyricLine] = []
        let rows = raw.components(separatedBy: .newlines)

        for row in rows {
            let trimmed = row.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("{") else { continue }
            let nsRow = trimmed as NSString
            guard let lineMatch = linePattern?.firstMatch(in: trimmed, range: NSRange(location: 0, length: nsRow.length)),
                  lineMatch.numberOfRanges >= 4 else { continue }

            let startMs = Double(nsRow.substring(with: lineMatch.range(at: 1))) ?? 0
            let durMs = Double(nsRow.substring(with: lineMatch.range(at: 2))) ?? 0
            let body = nsRow.substring(with: lineMatch.range(at: 3))
            let nsBody = body as NSString

            var words: [LyricWord] = []
            var fullText = ""
            if let matches = wordPattern?.matches(in: body, range: NSRange(location: 0, length: nsBody.length)) {
                for (wIdx, match) in matches.enumerated() where match.numberOfRanges >= 4 {
                    let wStart = (Double(nsBody.substring(with: match.range(at: 1))) ?? startMs) / 1000.0
                    let wDur = (Double(nsBody.substring(with: match.range(at: 2))) ?? 0) / 1000.0
                    let wText = nsBody.substring(with: match.range(at: 3))
                    words.append(LyricWord(id: wIdx, text: wText, startTime: wStart, duration: max(0.05, wDur)))
                    fullText += wText
                }
            }

            let cleaned = fullText.trimmingCharacters(in: .whitespaces)
            guard !cleaned.isEmpty else { continue }

            result.append(LyricLine(
                id: result.count,
                startTime: startMs / 1000.0,
                duration: max(0.5, durMs / 1000.0),
                text: cleaned,
                words: words
            ))
        }

        return result.sorted { $0.startTime < $1.startTime }
            .enumerated()
            .map { idx, item in
                LyricLine(
                    id: idx,
                    startTime: item.startTime,
                    duration: item.duration,
                    text: item.text,
                    translation: item.translation,
                    words: item.words
                )
            }
    }

    /// Parse standard LRC format supporting multiple timestamps per line: `[mm:ss.xx]Text`
    public static func parseLRC(_ raw: String) -> [LyricLine] {
        let tagPattern = try? NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[\.:](\d{1,3}))?\]"#)
        var entries: [(TimeInterval, String)] = []

        for row in raw.components(separatedBy: .newlines) {
            let trimmed = row.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let nsRow = trimmed as NSString
            guard let matches = tagPattern?.matches(in: trimmed, range: NSRange(location: 0, length: nsRow.length)),
                  !matches.isEmpty else { continue }

            let lastEnd = matches.last!.range.location + matches.last!.range.length
            let text = nsRow.substring(from: lastEnd).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }

            for match in matches {
                let mins = Double(nsRow.substring(with: match.range(at: 1))) ?? 0
                let secs = Double(nsRow.substring(with: match.range(at: 2))) ?? 0
                var frac: Double = 0
                if match.range(at: 3).location != NSNotFound {
                    let fracStr = nsRow.substring(with: match.range(at: 3))
                    if fracStr.count == 1 {
                        frac = (Double(fracStr) ?? 0) / 10.0
                    } else if fracStr.count == 2 {
                        frac = (Double(fracStr) ?? 0) / 100.0
                    } else {
                        frac = (Double(fracStr) ?? 0) / 1000.0
                    }
                }
                entries.append((mins * 60.0 + secs + frac, text))
            }
        }

        entries.sort { $0.0 < $1.0 }
        return entries.enumerated().map { idx, item in
            let nextStart = idx + 1 < entries.count ? entries[idx + 1].0 : item.0 + 4.0
            let dur = max(0.5, min(15.0, nextStart - item.0))
            return LyricLine(id: idx, startTime: item.0, duration: dur, text: item.1)
        }
    }

    /// Find active lyric index for a given playback timestamp.
    public static func activeLineIndex(in lines: [LyricLine], at time: TimeInterval) -> Int? {
        guard !lines.isEmpty else { return nil }
        var low = 0
        var high = lines.count - 1
        var answer: Int?
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].startTime <= time + 0.08 {
                answer = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return answer
    }

    private static func mergeTranslations(lines: [LyricLine], translations: [LyricLine]) -> [LyricLine] {
        var updated = lines
        for idx in updated.indices {
            let target = updated[idx].startTime
            if let closest = translations.min(by: { abs($0.startTime - target) < abs($1.startTime - target) }),
               abs(closest.startTime - target) <= 0.65 {
                updated[idx].translation = closest.text
            }
        }
        return updated
    }
}
