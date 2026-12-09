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

/// Raw JSON schema expected from the LLM.
struct RawCurationResponse: Decodable {
    let titleSuggestion: String?
    let editorialNote: String?
    let sequence: [RawEntry]

    struct RawEntry: Decodable {
        let id: String
        let energy: Int?
        let mood: String?
        let transitionNote: String?
    }
}

/// Validates and repairs LLM output so zero tracks are ever lost, duplicated, or hallucinated.
public enum CurationValidator {
    public static func validate(
        rawJSON: String,
        inputTracks: [UnifiedTrack]
    ) throws -> CurationPlan {
        let cleaned = extractJSONObject(from: rawJSON)
        guard let data = cleaned.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(RawCurationResponse.self, from: data) else {
            throw AICuratorError.malformedAIResponse("未返回合法 JSON 序列")
        }

        let trackMap = Dictionary(uniqueKeysWithValues: inputTracks.map { ($0.id, $0) })
        var seen = Set<String>()
        var validEntries: [CuratedTrackEntry] = []
        var orderedTracks: [UnifiedTrack] = []

        for raw in decoded.sequence {
            guard let track = trackMap[raw.id], !seen.contains(raw.id) else { continue }
            seen.insert(raw.id)
            validEntries.append(CuratedTrackEntry(
                id: raw.id,
                energy: raw.energy ?? 55,
                mood: raw.mood ?? "流畅",
                transitionNote: raw.transitionNote ?? ""
            ))
            orderedTracks.append(track)
        }

        // Append any tracks the model accidentally omitted so user never loses a single song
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

        guard !orderedTracks.isEmpty else {
            throw AICuratorError.malformedAIResponse("有效曲目为空")
        }

        let energyById = Dictionary(uniqueKeysWithValues: validEntries.map { ($0.id, $0.energy) })
        let baseline = inputTracks.map { energyById[$0.id] ?? 50 }

        return CurationPlan(
            titleSuggestion: decoded.titleSuggestion ?? "",
            editorialNote: decoded.editorialNote ?? "已根据氛围与节奏衔接重新编排歌单顺序。",
            entries: validEntries,
            orderedTracks: orderedTracks,
            originalEnergyBaseline: baseline
        )
    }

    /// Strips markdown code fences (```json ... ```) and extracts the outermost JSON object.
    public static func extractJSONObject(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = trimmed.firstIndex(of: "{"),
              let end = trimmed.lastIndex(of: "}") else {
            return trimmed
        }
        return String(trimmed[start...end])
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

        // For very large playlists (> 80 tracks), curate the first 80 in detail and preserve tail cleanly
        let workingTracks = Array(tracks.prefix(80))
        let overflowTracks = tracks.count > 80 ? Array(tracks.dropFirst(80)) : []

        let systemPrompt = """
        You are an elite Apple Music & Hi-Fi vinyl music director specializing in cross-genre playlist sequencing (Mandopop, Cantopop, J-Pop, Western Pop/Indie/R&B/Electronic/Classical).
        Your goal is to reorder the user's tracks so the listening experience feels cohesive, emotionally resonant, and sonically seamless — like a handcrafted album or master DJ set.
        Rules:
        1. Include EVERY input track `id` EXACTLY ONCE in `sequence`. Never invent or drop any `id`.
        2. Avoid consecutive songs by the same artist unless stylistically unavoidable.
        3. Estimate an `energy` integer (0-100) for each track, a concise Chinese 2-4 char `mood` tag, and a short Chinese `transitionNote` (<= 18 chars) explaining the sonic/emotional bridge.
        4. Write a tasteful Chinese `editorialNote` (<= 90 chars) describing the overall arc.
        5. Respond ONLY with a valid JSON object matching this exact schema:
        {
          "titleSuggestion": "string",
          "editorialNote": "string",
          "sequence": [
            { "id": "exact_track_id", "energy": 65, "mood": "微醺", "transitionNote": "柔和钢琴引入" }
          ]
        }
        """

        let trackLines = workingTracks.enumerated().map { idx, t in
            let meta = [t.album, t.genre, t.releaseYear.map(String.init)]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            return "\(idx + 1). id=\"\(t.id)\" | \(t.title) - \(t.artist) (\(t.formattedDuration))\(meta.isEmpty ? "" : " [\(meta)]")"
        }.joined(separator: "\n")

        let userPrompt = """
        歌单名称：\(playlistName)
        编排风格：\(style.rawValue)
        编排指引：\(style.promptGuideline)
        \(customInstruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "用户附加要求：\(customInstruction)")

        曲目列表（共 \(workingTracks.count) 首）：
        \(trackLines)
        """

        let requestBody: [String: Any] = [
            "model": config.model,
            "temperature": config.temperature,
            "response_format": ["type": "json_object"],
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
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
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw AICuratorError.malformedAIResponse("缺少 choices[0].message.content")
        }
        return content
    }
}
