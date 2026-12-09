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

    /// Parses Apple Music official TTML XML (both line-synced `<p begin="..." end="...">` and
    /// syllable/word-level `<span begin="..." end="...">word</span>` with optional translations).
    public static func parseTTML(_ xml: String) -> [LyricLine] {
        guard !xml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let pPattern = try? NSRegularExpression(
            pattern: #"<p\b[^>]*begin="([^"]+)"[^>]*end="([^"]+)"[^>]*>(.*?)</p>"#,
            options: [.dotMatchesLineSeparators]
        )
        let spanPattern = try? NSRegularExpression(
            pattern: #"<span\b[^>]*begin="([^"]+)"[^>]*end="([^"]+)"[^>]*>(.*?)</span>"#,
            options: [.dotMatchesLineSeparators]
        )
        let transPattern = try? NSRegularExpression(
            pattern: #"<span\b[^>]*x-role="translation"[^>]*>(.*?)</span>"#,
            options: [.dotMatchesLineSeparators]
        )
        let tagStrip = try? NSRegularExpression(pattern: #"<[^>]+>"#, options: [])

        let nsXML = xml as NSString
        guard let pMatches = pPattern?.matches(in: xml, range: NSRange(location: 0, length: nsXML.length)) else {
            return []
        }

        var result: [LyricLine] = []
        for match in pMatches where match.numberOfRanges >= 4 {
            let start = parseTTMLTimestamp(nsXML.substring(with: match.range(at: 1)))
            let end = parseTTMLTimestamp(nsXML.substring(with: match.range(at: 2)))
            var inner = nsXML.substring(with: match.range(at: 3))

            // Extract inline translation span if present
            var translation: String?
            let nsInner = inner as NSString
            if let tMatch = transPattern?.firstMatch(in: inner, range: NSRange(location: 0, length: nsInner.length)),
               tMatch.numberOfRanges >= 2 {
                let rawTrans = nsInner.substring(with: tMatch.range(at: 1))
                translation = decodeXMLEntities(stripTags(rawTrans, regex: tagStrip)).trimmingCharacters(in: .whitespacesAndNewlines)
                inner = nsInner.replacingCharacters(in: tMatch.range, with: "")
            }

            // Extract word-level syllable spans
            var words: [LyricWord] = []
            let nsBody = inner as NSString
            if let sMatches = spanPattern?.matches(in: inner, range: NSRange(location: 0, length: nsBody.length)),
               !sMatches.isEmpty {
                for (wIdx, sMatch) in sMatches.enumerated() where sMatch.numberOfRanges >= 4 {
                    let wStart = parseTTMLTimestamp(nsBody.substring(with: sMatch.range(at: 1)))
                    let wEnd = parseTTMLTimestamp(nsBody.substring(with: sMatch.range(at: 2)))
                    let wText = decodeXMLEntities(stripTags(nsBody.substring(with: sMatch.range(at: 3)), regex: tagStrip))
                    guard !wText.isEmpty else { continue }
                    words.append(LyricWord(id: wIdx, text: wText, startTime: wStart, duration: max(0.05, wEnd - wStart)))
                }
            }

            let plainText = decodeXMLEntities(stripTags(inner, regex: tagStrip))
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !plainText.isEmpty else { continue }

            result.append(LyricLine(
                id: result.count,
                startTime: start,
                duration: max(0.4, end - start),
                text: plainText,
                translation: translation,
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

    /// Cleans track titles like "First Love (Remastered 2022)" for accurate cross-platform lyric matching.
    public static func cleanTitleForMatching(_ title: String) -> String {
        let stripped = title.replacingOccurrences(
            of: #"\s*[\(\[（【][^)\]}）】]*(remaster|mix|version|live|feat\.?|ft\.?|bonus|deluxe|radio|edit|stereo|mono|soundtrack|ost)[^)\]}）】]*[\)\]）】]"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Merges translations from a secondary lyric source onto primary lines by closest timestamp.
    public static func attachTranslations(to primary: [LyricLine], from secondary: [LyricLine]) -> [LyricLine] {
        guard !primary.isEmpty, !secondary.isEmpty else { return primary }
        var updated = primary
        for idx in updated.indices {
            if let existing = updated[idx].translation, !existing.isEmpty { continue }
            let target = updated[idx].startTime
            if let closest = secondary.min(by: { abs($0.startTime - target) < abs($1.startTime - target) }),
               abs(closest.startTime - target) <= 1.2 {
                if let tr = closest.translation, !tr.isEmpty {
                    updated[idx].translation = tr
                }
            }
        }
        return updated
    }

    private static func parseTTMLTimestamp(_ raw: String) -> TimeInterval {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasSuffix("s") {
            return Double(cleaned.dropLast()) ?? 0
        }
        let parts = cleaned.split(separator: ":")
        if parts.count == 3 {
            let h = Double(parts[0]) ?? 0
            let m = Double(parts[1]) ?? 0
            let s = Double(parts[2]) ?? 0
            return h * 3600 + m * 60 + s
        } else if parts.count == 2 {
            let m = Double(parts[0]) ?? 0
            let s = Double(parts[1]) ?? 0
            return m * 60 + s
        }
        return Double(cleaned) ?? 0
    }

    private static func stripTags(_ text: String, regex: NSRegularExpression?) -> String {
        guard let regex else { return text }
        let ns = text as NSString
        return regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: "")
    }

    private static func decodeXMLEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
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
