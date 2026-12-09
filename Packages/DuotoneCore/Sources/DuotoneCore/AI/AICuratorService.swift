import Foundation

public enum AICuratorError: LocalizedError {
    case missingAPIKey
    case invalidEndpoint
    case emptyPlaylist
    case networkFailure(String)
    case malformedAIResponse(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey: return "请先在「设置 → AI 歌单导演」中填入你的 API Key"
        case .invalidEndpoint: return "AI 接口地址格式无效"
        case .emptyPlaylist: return "歌单至少需要 2 首歌曲才能进行智能排歌"
        case .networkFailure(let msg): return "AI 请求失败：\(msg)"
        case .malformedAIResponse(let detail): return "AI 返回内容解析失败：\(detail)"
        }
    }
}

/// Validates and repairs LLM output so zero tracks are ever lost, duplicated, or hallucinated.
/// Tolerates float/string energies, alternate JSON keys, plain ID/index arrays, markdown fences,
/// reasoning tags (`<think>...</think>`), and length-truncated JSON tails from DeepSeek/Gemini/OpenAI.
public enum CurationValidator {
    public static func validate(
        rawJSON: String,
        inputTracks: [UnifiedTrack]
    ) throws -> CurationPlan {
        let stripped = stripThinkingAndFences(rawJSON)
        guard let parsed = parseFlexibleJSON(from: stripped) else {
            let preview = String(stripped.prefix(120)).replacingOccurrences(of: "\n", with: " ")
            throw AICuratorError.malformedAIResponse("未返回合法 JSON 序列（片段：\(preview)）")
        }

        let trackById = Dictionary(uniqueKeysWithValues: inputTracks.map { ($0.id, $0) })
        let trackByPlatformId = Dictionary(inputTracks.map { ($0.platformId, $0) }, uniquingKeysWith: { first, _ in first })

        var titleSuggestion = ""
        var editorialNote = ""
        var rawItems: [Any] = []

        if let dict = parsed as? [String: Any] {
            titleSuggestion = (dict["titleSuggestion"] as? String)
                ?? (dict["title_suggestion"] as? String)
                ?? (dict["title"] as? String)
                ?? ""
            editorialNote = (dict["editorialNote"] as? String)
                ?? (dict["editorial_note"] as? String)
                ?? (dict["summary"] as? String)
                ?? (dict["note"] as? String)
                ?? ""

            let seqKeys = ["sequence", "tracks", "playlist", "songs", "order", "items", "list"]
            for key in seqKeys {
                if let arr = dict[key] as? [Any], !arr.isEmpty {
                    rawItems = arr
                    break
                }
            }
        } else if let arr = parsed as? [Any] {
            rawItems = arr
        }

        var seen = Set<String>()
        var validEntries: [CuratedTrackEntry] = []
        var orderedTracks: [UnifiedTrack] = []

        func resolveTrack(rawId: Any?) -> UnifiedTrack? {
            if let s = rawId as? String {
                let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if let exact = trackById[trimmed] { return exact }
                if let byPlat = trackByPlatformId[trimmed] { return byPlat }
                // Support 1-based numeric index strings like "1", "#1", "1."
                let digits = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "#. "))
                if let idx = Int(digits), idx >= 1, idx <= inputTracks.count {
                    return inputTracks[idx - 1]
                }
            } else if let num = rawId as? NSNumber {
                let idx = num.intValue
                if let byPlat = trackByPlatformId[String(idx)] { return byPlat }
                if idx >= 1 && idx <= inputTracks.count {
                    return inputTracks[idx - 1]
                }
            }
            return nil
        }

        func parseEnergy(_ raw: Any?) -> Int {
            if let i = raw as? Int { return min(100, max(0, i)) }
            if let d = raw as? Double { return min(100, max(0, Int(d.rounded()))) }
            if let n = raw as? NSNumber { return min(100, max(0, Int(n.doubleValue.rounded()))) }
            if let s = raw as? String, let d = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return min(100, max(0, Int(d.rounded())))
            }
            return 55
        }

        for item in rawItems {
            if let entryDict = item as? [String: Any] {
                let rawId = entryDict["id"] ?? entryDict["trackId"] ?? entryDict["track_id"] ?? entryDict["index"] ?? entryDict["i"]
                guard let track = resolveTrack(rawId: rawId), !seen.contains(track.id) else { continue }
                seen.insert(track.id)
                let energy = parseEnergy(entryDict["energy"] ?? entryDict["e"])
                let mood = (entryDict["mood"] as? String)
                    ?? (entryDict["m"] as? String)
                    ?? (entryDict["tag"] as? String)
                    ?? "流畅"
                let note = (entryDict["transitionNote"] as? String)
                    ?? (entryDict["transition_note"] as? String)
                    ?? (entryDict["note"] as? String)
                    ?? (entryDict["n"] as? String)
                    ?? ""
                validEntries.append(CuratedTrackEntry(
                    id: track.id,
                    energy: energy,
                    mood: mood,
                    transitionNote: note
                ))
                orderedTracks.append(track)
            } else if let track = resolveTrack(rawId: item), !seen.contains(track.id) {
                // Plain array of track IDs or 1-based indices
                seen.insert(track.id)
                validEntries.append(CuratedTrackEntry(
                    id: track.id,
                    energy: 55,
                    mood: "流畅",
                    transitionNote: ""
                ))
                orderedTracks.append(track)
            }
        }

        // If the model failed to match ANY tracks at all, surface an informative error rather than silently returning unchanged order
        guard !validEntries.isEmpty else {
            throw AICuratorError.malformedAIResponse("模型未匹配到任何有效曲目 ID")
        }

        // Append any tracks the model accidentally omitted (or were cut off by max_tokens) so user never loses a single song
        for track in inputTracks where !seen.contains(track.id) {
            seen.insert(track.id)
            validEntries.append(CuratedTrackEntry(
                id: track.id,
                energy: 50,
                mood: "延续",
                transitionNote: "保留原歌单曲目"
            ))
            orderedTracks.append(track)
        }

        let energyById = Dictionary(uniqueKeysWithValues: validEntries.map { ($0.id, $0.energy) })
        let baseline = inputTracks.map { energyById[$0.id] ?? 50 }

        return CurationPlan(
            titleSuggestion: titleSuggestion,
            editorialNote: editorialNote.isEmpty ? "已根据氛围与节奏衔接重新编排歌单顺序。" : editorialNote,
            entries: validEntries,
            orderedTracks: orderedTracks,
            originalEnergyBaseline: baseline
        )
    }

    /// Removes `<think>...</think>` blocks (DeepSeek R1 / reasoning models) and markdown code fences.
    public static func stripThinkingAndFences(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let regex = try? NSRegularExpression(pattern: "<think>[\\s\\S]*?</think>", options: [.caseInsensitive]) {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        }
        s = s.replacingOccurrences(of: "```json", with: "", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "```", with: "")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Strips markdown code fences and extracts the outermost JSON object or array.
    public static func extractJSONObject(from text: String) -> String {
        let trimmed = stripThinkingAndFences(text)
        if let start = trimmed.firstIndex(of: "{"),
           let end = trimmed.lastIndex(of: "}"),
           start <= end {
            return String(trimmed[start...end])
        }
        if let start = trimmed.firstIndex(of: "["),
           let end = trimmed.lastIndex(of: "]"),
           start <= end {
            return String(trimmed[start...end])
        }
        return trimmed
    }

    /// Parses valid JSON directly, or repairs length-truncated JSON objects/arrays cleanly.
    private static func parseFlexibleJSON(from text: String) -> Any? {
        let extracted = extractJSONObject(from: text)
        if let data = extracted.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            return obj
        }

        // Repair trailing commas (e.g. `}, ]` -> `}]`)
        if let trailingComma = try? NSRegularExpression(pattern: ",\\s*([\\]\\}])") {
            let fixed = trailingComma.stringByReplacingMatches(
                in: extracted,
                range: NSRange(extracted.startIndex..., in: extracted),
                withTemplate: "$1"
            )
            if let data = fixed.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                return obj
            }
        }

        // Repair truncated JSON when DeepSeek/LLM hits max_tokens mid-sequence:
        // Trim back to the last complete `}` inside the array and close `]}`!
        guard let objStart = text.firstIndex(of: "{") else { return nil }
        let slice = String(text[objStart...])
        var searchEnd = slice.endIndex
        for _ in 0..<8 {
            guard let braceRange = slice.range(of: "}", options: .backwards, range: slice.startIndex..<searchEnd) else {
                break
            }
            let prefix = String(slice[..<braceRange.upperBound])
            for closing in ["]}", "}", "]}"] {
                let candidate = prefix + closing
                if let data = candidate.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                    return obj
                }
            }
            searchEnd = braceRange.lowerBound
        }

        // Final regex rescue: extract every complete `{"id":...}` or `{"i":...}` entry individually
        if let entryRegex = try? NSRegularExpression(pattern: "\\{[^{}]*\"(?:id|i|index)\"\\s*:[^{}]*\\}") {
            let matches = entryRegex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            var rescued: [[String: Any]] = []
            for m in matches {
                if let r = Range(m.range, in: text),
                   let d = String(text[r]).data(using: .utf8),
                   let dict = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    rescued.append(dict)
                }
            }
            if !rescued.isEmpty {
                return ["sequence": rescued]
            }
        }

        return nil
    }
}

/// Provider-agnostic OpenAI-compatible client (supports Gemini, DeepSeek, OpenAI, OpenRouter, Custom).
public actor AICuratorService {
    public static let shared = AICuratorService()
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func curatePlaylist(
        tracks: [UnifiedTrack],
        playlistName: String,
        style: CurationStyle,
        customInstruction: String = "",
        config: AIConfiguration,
        apiKey: String
    ) async throws -> CurationPlan {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw AICuratorError.missingAPIKey }
        guard tracks.count >= 2 else { throw AICuratorError.emptyPlaylist }
        guard let endpoint = URL(string: config.baseURL) else { throw AICuratorError.invalidEndpoint }

        // Curate up to 80 tracks cleanly in one shot without blowing model output token caps
        let workingTracks = Array(tracks.prefix(80))
        let overflowTracks = tracks.count > 80 ? Array(tracks.dropFirst(80)) : []

        let systemPrompt = """
        You are an elite music director specializing in cross-genre playlist sequencing (Mandopop, Cantopop, J-Pop, Western Pop/Indie/R&B/Electronic/Classical).
        Reorder the user's tracks into a cohesive, emotionally resonant listening arc.
        Rules:
        1. Include EVERY input track `id` EXACTLY ONCE in `sequence` (copy the exact `id` string like "am:123" or "ncm:456"). Never invent or drop any `id`.
        2. Avoid consecutive songs by the same artist unless stylistically unavoidable.
        3. For each track, provide integer `energy` (0-100), concise Chinese 2-4 char `mood`, and brief Chinese `transitionNote` (<= 12 chars) to keep output compact.
        4. Provide a concise Chinese `editorialNote` (<= 80 chars) describing the overall arc.
        5. Output ONLY a single raw JSON object (no markdown, no explanation) matching:
        {"titleSuggestion":"string","editorialNote":"string","sequence":[{"id":"exact_id","energy":65,"mood":"微醺","transitionNote":"柔和钢琴引入"}]}
        """

        let trackLines = workingTracks.enumerated().map { idx, t in
            let meta = [t.album, t.genre, t.releaseYear.map(String.init)]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: "·")
            return "\(idx + 1). id=\"\(t.id)\" | \(t.title) - \(t.artist) (\(t.formattedDuration))\(meta.isEmpty ? "" : " [\(meta)]")"
        }.joined(separator: "\n")

        let userPrompt = """
        歌单名称：\(playlistName)
        编排风格：\(style.rawValue)
        编排指引：\(style.promptGuideline)
        \(customInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "用户附加要求：\(customInstruction)")

        请返回严格合法的 JSON 对象。曲目列表（共 \(workingTracks.count) 首）：
        \(trackLines)
        """

        var requestBody: [String: Any] = [
            "model": config.model,
            "temperature": config.temperature,
            "max_tokens": 8192,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]

        // Only pass response_format json_object for models that support it (skip deepseek-reasoner / o1 / o3)
        let modelLower = config.model.lowercased()
        let isReasoningModel = modelLower.contains("reasoner") || modelLower.hasPrefix("o1") || modelLower.hasPrefix("o3")
        if !isReasoningModel {
            requestBody["response_format"] = ["type": "json_object"]
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 110
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AICuratorError.networkFailure("无效 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AICuratorError.networkFailure("HTTP \(http.statusCode): \(body.prefix(240))")
        }

        let content = try extractAssistantContent(from: data)
        var plan = try CurationValidator.validate(rawJSON: content, inputTracks: workingTracks)

        if !overflowTracks.isEmpty {
            let tailEntries = overflowTracks.map {
                CuratedTrackEntry(id: $0.id, energy: 50, mood: "延伸", transitionNote: "80首后延续曲目")
            }
            plan = CurationPlan(
                titleSuggestion: plan.titleSuggestion,
                editorialNote: plan.editorialNote,
                entries: plan.entries + tailEntries,
                orderedTracks: plan.orderedTracks + overflowTracks,
                originalEnergyBaseline: plan.originalEnergyBaseline + Array(repeating: 50, count: overflowTracks.count)
            )
        }
        return plan
    }

    /// Asks the configured LLM for companion songs matching the playlist's vibe that are NOT yet in the playlist.
    public func recommendCompanionTracks(
        basedOn tracks: [UnifiedTrack],
        playlistName: String,
        style: CurationStyle,
        customInstruction: String = "",
        count: Int = 8,
        config: AIConfiguration,
        apiKey: String
    ) async throws -> [AICompanionRecommendation] {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw AICuratorError.missingAPIKey }
        guard !tracks.isEmpty else { throw AICuratorError.emptyPlaylist }
        guard let endpoint = URL(string: config.baseURL) else { throw AICuratorError.invalidEndpoint }

        let sample = Array(tracks.prefix(40))
        let existingList = sample.map { "\($0.title) - \($0.artist)" }.joined(separator: "\n")

        let systemPrompt = """
        You are a master music curator with deep knowledge of Mandopop, Cantopop, J-Pop, Western Pop, R&B, Indie, Electronic, and Jazz.
        Based on the user's existing playlist, recommend \(count) real, well-known or hidden-gem companion songs that are NOT already in the list and fit its mood, production texture, and aesthetic.
        Output ONLY a single raw JSON object (no markdown, no explanation):
        {"recommendations":[{"title":"Song Name","artist":"Artist Name","mood":"微醺","reason":"<=20字中文推荐理由"}]}
        """

        let userPrompt = """
        歌单名称：\(playlistName)
        期望氛围：\(style.rawValue)（\(style.subtitle)）
        \(customInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "补充要求：\(customInstruction)")

        已有曲目（请勿重复推荐以下歌曲）：
        \(existingList)

        请返回包含 \(count) 首高契合度补歌建议的严格 JSON 对象。
        """

        var requestBody: [String: Any] = [
            "model": config.model,
            "temperature": min(0.85, max(0.5, config.temperature + 0.2)),
            "max_tokens": 2048,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]

        let modelLower = config.model.lowercased()
        let isReasoningModel = modelLower.contains("reasoner") || modelLower.hasPrefix("o1") || modelLower.hasPrefix("o3")
        if !isReasoningModel {
            requestBody["response_format"] = ["type": "json_object"]
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 75
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AICuratorError.networkFailure("无效 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AICuratorError.networkFailure("HTTP \(http.statusCode): \(body.prefix(240))")
        }

        let content = try extractAssistantContent(from: data)
        let cleaned = CurationValidator.extractJSONObject(from: content)
        guard let jsonData = cleaned.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: jsonData, options: [.fragmentsAllowed]) else {
            throw AICuratorError.malformedAIResponse("补歌建议 JSON 解析失败")
        }

        var rawArr: [[String: Any]] = []
        if let dict = parsed as? [String: Any] {
            for key in ["recommendations", "songs", "tracks", "items", "list"] {
                if let arr = dict[key] as? [[String: Any]], !arr.isEmpty {
                    rawArr = arr
                    break
                }
            }
        } else if let arr = parsed as? [[String: Any]] {
            rawArr = arr
        }

        let existingTitles = Set(tracks.map { LyricsParser.cleanTitleForMatching($0.title).lowercased() })
        var seen = Set<String>()
        var results: [AICompanionRecommendation] = []
        for item in rawArr {
            let title = ((item["title"] as? String) ?? (item["name"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let artist = ((item["artist"] as? String) ?? (item["singer"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !artist.isEmpty else { continue }
            let cleanKey = LyricsParser.cleanTitleForMatching(title).lowercased()
            guard !existingTitles.contains(cleanKey), seen.insert(cleanKey).inserted else { continue }
            let mood = (item["mood"] as? String) ?? "推荐"
            let reason = (item["reason"] as? String) ?? (item["note"] as? String) ?? "契合当前歌单氛围"
            results.append(AICompanionRecommendation(title: title, artist: artist, mood: mood, reason: reason))
        }
        guard !results.isEmpty else {
            throw AICuratorError.malformedAIResponse("未解析到有效补歌建议")
        }
        return results
    }

    public func testConnection(config: AIConfiguration, apiKey: String) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw AICuratorError.missingAPIKey }
        guard let endpoint = URL(string: config.baseURL) else { throw AICuratorError.invalidEndpoint }

        let body: [String: Any] = [
            "model": config.model,
            "max_tokens": 24,
            "messages": [
                ["role": "user", "content": "Reply with OK"]
            ]
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AICuratorError.networkFailure("无响应")
        }
        guard (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? ""
            throw AICuratorError.networkFailure("HTTP \(http.statusCode): \(errText.prefix(160))")
        }
        let reply = try extractAssistantContent(from: data)
        return reply.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractAssistantContent(from data: Data) throws -> String {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw AICuratorError.malformedAIResponse("缺少 choices[0].message")
        }
        if let content = message["content"] as? String, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return content
        }
        // Some reasoning/multimodal providers return content as array of text parts or in reasoning_content
        if let parts = message["content"] as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
            if !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return joined
            }
        }
        if let reasoning = message["reasoning_content"] as? String, !reasoning.isEmpty {
            return reasoning
        }
        throw AICuratorError.malformedAIResponse("AI 返回正文为空")
    }
}
